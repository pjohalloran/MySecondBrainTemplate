#!/bin/bash
# Run as ./scripts/nightly-ingest.sh (or bash scripts/nightly-ingest.sh), never with `source` or `.`:
# sourcing runs its exit/set -e in your own shell and closes the Terminal window.
(return 0 2>/dev/null) && { echo "Don't source this; run it as ./scripts/nightly-ingest.sh" >&2; return 1; }
# Scheduled ingest (despite the name, runs whenever launchd fires it).
#
# It NEVER touches your live vault folder, so it cannot collide with Obsidian or Obsidian Git:
#   1. keep a throwaway clone of origin in a cache folder (created on first run, reset to origin on every run)
#   2. find raw/ files already pushed to origin that no source page lists yet
#   3. let the agent ingest them in the clone, allowed to write only under wiki/ (Claude: enforced by its
#      tool rules; Codex: anything it changes outside wiki/ is thrown away afterwards), with turn and time limits
#   4. safety checks (raw/ untouched, nothing but wiki/ changed, scripts/check-vault.sh green)
#   5. commit, rebase onto origin, push. Obsidian Git then pulls the result into your vault.
# Only clips that Obsidian Git has already pushed are ingested; the next run picks up the rest.
#
# Options (environment variables):
#   AGENT=claude|codex      which CLI does the ingest (default: claude)
#   DRY_RUN=1               update the throwaway clone and list what would be ingested; no agent, no commit, no push
#   NO_PUSH=1               ingest and commit in the throwaway clone only (the next run throws it away; inspect it first)
#   MAX_TURNS=60            Claude only: stop after this many agent turns
#   AGENT_TIMEOUT=1800      stop the agent after this many seconds
#   INGEST_STATE_DIR=...    where the throwaway clone and lock live (default: ~/Library/Caches/second-brain-ingest/<vault> on
#                           macOS, ~/.cache/second-brain-ingest/<vault> elsewhere)
#   INGEST_ORIGIN, BRANCH   remote URL and branch to use (default: this vault's origin and current branch)
#
# Exit codes: 0 = done, nothing to do, or no network; 1 = stopped (see log; nothing was pushed); 2 = setup problem.
set -euo pipefail

# launchd gives a minimal PATH. Append the usual install locations (your own PATH still wins when run by hand).
export PATH="$PATH:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin"

VAULT="$(cd "$(dirname "$0")/.." && pwd)"
AGENT="${AGENT:-claude}"
DRY_RUN="${DRY_RUN:-0}"
NO_PUSH="${NO_PUSH:-0}"
MAX_TURNS="${MAX_TURNS:-60}"
AGENT_TIMEOUT="${AGENT_TIMEOUT:-1800}"
log() { echo "$(date '+%F %T') $*"; }
# Never run git hooks (a hook planted in the throwaway clone must not run with your privileges).
git() { command git -c core.quotePath=false -c core.hooksPath=/dev/null "$@"; }

# --- Preconditions -----------------------------------------------------------
case "$AGENT" in
  claude|codex) ;;
  *) log "ERROR unknown AGENT=$AGENT (use claude or codex)"; exit 2 ;;
esac
if ! command -v "$AGENT" >/dev/null 2>&1; then
  log "ERROR '$AGENT' not found on PATH ($PATH). Add its folder to PATH in the launchd plist."; exit 2
fi
command -v perl >/dev/null 2>&1 || { log "ERROR perl not found (used for the agent time limit)"; exit 2; }
command -v python3 >/dev/null 2>&1 || { log "ERROR python3 not found (needed by scripts/check-vault.sh)"; exit 2; }

ORIGIN="${INGEST_ORIGIN:-$(command git -C "$VAULT" config --get remote.origin.url || true)}"
[[ -n "$ORIGIN" ]] || { log "ERROR the vault has no 'origin' remote (set INGEST_ORIGIN to override)"; exit 2; }
BRANCH="${BRANCH:-$(command git -C "$VAULT" symbolic-ref --short -q HEAD || true)}"
BRANCH="${BRANCH:-main}"

case "$(uname -s)" in
  Darwin) CACHE_BASE="$HOME/Library/Caches" ;;
  *)      CACHE_BASE="${XDG_CACHE_HOME:-$HOME/.cache}" ;;
esac
STATE="${INGEST_STATE_DIR:-$CACHE_BASE/second-brain-ingest/$(basename "$VAULT")}"
WORK="$STATE/work"
LOCK="$STATE/lock"
mkdir -p "$STATE"

# Fail instead of waiting for a passphrase or host-key prompt nobody can answer (unless you configured ssh yourself).
if [[ -z "${GIT_SSH_COMMAND:-}" && -z "$(command git -C "$VAULT" config --get core.sshCommand || true)" ]]; then
  export GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=20"
fi

# One run at a time. A lock older than 6 hours is left over from a crashed run, so clear it.
if [[ -d "$LOCK" && -n "$(find "$LOCK" -maxdepth 0 -mmin +360 2>/dev/null)" ]]; then
  log "removing stale lock from a crashed run"; rmdir "$LOCK" 2>/dev/null || true
fi
mkdir "$LOCK" 2>/dev/null || { log "already running, skipping"; exit 0; }
trap 'rmdir "$LOCK" 2>/dev/null || true' EXIT

w() { git -C "$WORK" "$@"; }   # git inside the throwaway clone

# --- Network git, with failures told apart -----------------------------------
# git_net <git args>: runs git; on failure sets LAST_KIND (network | auth | rejected | other) and LAST_ERR.
# Network failures are retried for ~3 minutes (right after wake or login the network may not be up yet).
LAST_KIND=""; LAST_ERR=""
classify() {
  if   grep -qiE 'could not resolve|network is unreachable|timed out|connection (refused|reset|closed)|no route to host|temporary failure|name or service not known' <<<"$1"; then echo network
  elif grep -qiE 'permission denied|publickey|authentication failed|host key verification|access denied|repository not found' <<<"$1"; then echo auth
  elif grep -qiE 'rejected|non-fast-forward|fetch first|failed to update ref' <<<"$1"; then echo rejected
  else echo other; fi
}
git_net() {
  local tries=0
  while true; do
    if LAST_ERR="$(git "$@" 2>&1)"; then LAST_KIND=""; return 0; fi
    LAST_KIND="$(classify "$LAST_ERR")"
    if [[ "$LAST_KIND" == "network" ]]; then
      tries=$((tries + 1))
      [[ "$tries" -ge 6 ]] && return 1
      log "network not ready, retrying in 30s"; sleep 30; continue
    fi
    return 1
  done
}
# Report a git_net failure. Returns the exit code to use.
report_git_failure() {
  case "$LAST_KIND" in
    network) log "no network (tried 6 times): $1 skipped"; return 0 ;;
    auth)    log "ERROR authentication failed for $ORIGIN ($1). Check the SSH key works without a prompt (ssh-add, AddKeysToAgent/UseKeychain). git said:"
             echo "$LAST_ERR" | sed 's/^/    /'; return 1 ;;
    *)       log "ERROR $1 failed. git said:"; echo "$LAST_ERR" | sed 's/^/    /'; return 1 ;;
  esac
}

# --- Throwaway clone: create or reset to origin ------------------------------
# Safety: it is only ever reset or deleted if it carries this script's marker and points at the same origin.
workcopy_is_ours() {
  [[ -d "$WORK/.git" && "$(w config --get second-brain.workcopy || true)" == "1" \
     && "$(w config --get remote.origin.url || true)" == "$ORIGIN" ]]
}
fresh_clone() {
  if [[ -e "$WORK" ]]; then
    workcopy_is_ours || { log "ERROR $WORK exists but is not this script's working copy for $ORIGIN; delete it by hand and rerun"; exit 2; }
    [[ "$WORK" == */second-brain-ingest/*/work ]] || { log "ERROR refusing to delete unexpected path $WORK"; exit 2; }
    rm -rf -- "$WORK"
  fi
  log "cloning $ORIGIN into $WORK"
  if ! git_net clone --quiet --branch "$BRANCH" "$ORIGIN" "$WORK"; then
    report_git_failure "clone"; exit $?
  fi
  w config second-brain.workcopy 1
}
refresh_workcopy() {
  if [[ ! -e "$WORK" ]]; then fresh_clone; return; fi
  workcopy_is_ours || { log "ERROR $WORK exists but is not this script's working copy for $ORIGIN; delete it by hand and rerun"; exit 2; }
  if ! git_net -C "$WORK" fetch --quiet origin "$BRANCH"; then
    report_git_failure "fetch"; exit $?
  fi
  # Throw away whatever a previous run left behind (uncommitted edits, an unpushed commit).
  if ! { w checkout -q -f -B "$BRANCH" "origin/$BRANCH" && w reset -q --hard "origin/$BRANCH" && w clean -qfdx; }; then
    log "working copy looks damaged; recreating it"; fresh_clone
  fi
}
refresh_workcopy
cd "$WORK"
HEAD0="$(w rev-parse HEAD)"

# --- Anything new? -------------------------------------------------------------
# A raw file is ingested once its path appears in some wiki/sources page's `raw:` frontmatter.
# (-F fixed string, so filenames with spaces, brackets or % match literally)
NEW_FILES=""
while IFS= read -r -d '' f; do
  [[ "$(basename "$f")" == "README.md" ]] && continue
  if ! grep -rqF -- "\"$f\"" wiki/sources/ 2>/dev/null; then NEW_FILES="$NEW_FILES$f"$'\n'; fi
done < <(find raw -type f -name '*.md' -print0)

if [[ -z "$NEW_FILES" ]]; then log "no new raw files on origin/$BRANCH, nothing to ingest"; exit 0; fi
log "new raw files (on origin/$BRANCH):"; printf '%s' "$NEW_FILES" | sed 's/^/    /'
if [[ "$DRY_RUN" == "1" ]]; then
  log "DRY_RUN: would run $AGENT ($("$AGENT" --version 2>/dev/null | head -1 || echo 'version unknown')) in $WORK, then check, commit and push. Stopping here."
  exit 0
fi

# Starting point: the vault's own check must already pass on origin, or the run could never commit.
if ! scripts/check-vault.sh >/dev/null 2>&1; then
  log "ERROR origin/$BRANCH already fails scripts/check-vault.sh, so nothing can be committed. Run ./scripts/check-vault.sh in your vault, fix it and push."
  scripts/check-vault.sh 2>&1 | sed 's/^/    /' || true
  exit 1
fi

# --- Ingest (in the throwaway clone) -----------------------------------------------
CONFIG_SUM_BEFORE="$(cksum < .git/config)"
PROMPT="Read every file in .ai/rules/, then follow .ai/skills/ingest/SKILL.md for the new files in raw/ listed below. Only create or edit files under wiki/. Do not run any git commands and skip scripts/build-index.sh (skip the skill's pull, commit and index steps); this script handles git. New files:
$NEW_FILES"

run_agent() {
  case "$AGENT" in
    claude)
      # No acceptEdits: with only these rules allowed, anything else (an edit outside wiki/, other shell commands, the web)
      # is denied automatically in headless mode.
      perl -e 'alarm shift; exec @ARGV' "$AGENT_TIMEOUT" \
        claude -p "$PROMPT" --max-turns "$MAX_TURNS" \
        --allowedTools "Read" "Glob" "Grep" "Edit(wiki/**)" "Write(wiki/**)" \
          "Bash(scripts/search.sh:*)" "Bash(./scripts/search.sh:*)" "Bash(scripts/check-vault.sh)" "Bash(./scripts/check-vault.sh)" ;;
    codex)
      # Headless Codex: workspace-write sandbox (edits only inside the clone, no network) and approval_policy "never"
      # so it never waits for a prompt. It cannot be limited to wiki/, so anything else it changes is discarded below.
      perl -e 'alarm shift; exec @ARGV' "$AGENT_TIMEOUT" \
        codex exec --cd "$WORK" --sandbox workspace-write -c 'approval_policy="never"' "$PROMPT" ;;
  esac
}
log "ingesting with $AGENT in $WORK (limit ${AGENT_TIMEOUT}s)"
rc=0; run_agent || rc=$?
if [[ "$rc" -eq 142 ]]; then log "ERROR the agent hit the ${AGENT_TIMEOUT}s time limit; nothing was committed"; exit 1; fi
if [[ "$rc" -ne 0 ]]; then log "ERROR the agent exited with status $rc; nothing was committed"; exit 1; fi

# --- Safety checks before committing -----------------------------------------------
if [[ "$(w rev-parse HEAD)" != "$HEAD0" ]]; then log "ERROR the agent made its own commit; not publishing"; exit 1; fi
if [[ "$(cksum < .git/config)" != "$CONFIG_SUM_BEFORE" ]]; then log "ERROR the agent changed the clone's git config; not publishing"; exit 1; fi

TRACKED="$(mktemp)"; UNTRACKED="$(mktemp)"
trap 'rmdir "$LOCK" 2>/dev/null || true; rm -f "$TRACKED" "$UNTRACKED"' EXIT
w diff --name-only -z HEAD > "$TRACKED"
w ls-files --others --exclude-standard -z > "$UNTRACKED"

# raw/ is immutable: any change there means the agent misbehaved, so stop and publish nothing.
if tr '\0' '\n' < "$TRACKED" | grep -q '^raw/' || tr '\0' '\n' < "$UNTRACKED" | grep -q '^raw/'; then
  log "ERROR the agent changed raw/; nothing published (the next run starts clean)"; exit 1
fi
# Anything outside wiki/ is discarded (the agent was only allowed to write wiki/).
discard() {  # $1 = tracked|untracked, $2 = file with NUL-separated paths
  local p
  while IFS= read -r -d '' p; do
    case "$p" in wiki/*) continue ;; /*|*..*) log "ERROR odd path '$p'; not publishing"; exit 1 ;; esac
    log "discarding change outside wiki/: $p"
    if [[ "$1" == "tracked" ]]; then w checkout HEAD -- "$p"; else rm -f -- "$WORK/$p"; fi
  done < "$2"
}
discard tracked "$TRACKED"
discard untracked "$UNTRACKED"

if ! scripts/check-vault.sh; then log "ERROR scripts/check-vault.sh failed on the agent's result; not publishing (inspect: git -C $WORK status)"; exit 1; fi

# --- Commit, rebase, push -------------------------------------------------------------
if [[ -z "$(w status --porcelain)" ]]; then
  log "the agent made no changes to wiki/; the same files will be tried again next run"; exit 0
fi
if [[ -z "$(w config --get user.email || true)" ]]; then
  export GIT_AUTHOR_NAME="Second Brain ingest" GIT_AUTHOR_EMAIL="ingest@localhost"
  export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
fi
w add -- wiki
w commit -q --no-verify -m "Scheduled ingest $(date +%F)" -m "Ingested:
$NEW_FILES"
log "committed in the working copy"

if [[ "$NO_PUSH" == "1" ]]; then
  log "NO_PUSH: not pushing. Inspect with: git -C $WORK show --stat   (the next run discards this working copy)"; exit 0
fi

publish() {  # fetch, rebase onto origin, re-check, push; returns non-zero on failure
  git_net -C "$WORK" fetch --quiet origin "$BRANCH" || { report_git_failure "fetch before push" || true; return 1; }
  if ! w rebase --quiet "origin/$BRANCH" >/dev/null 2>&1; then
    w rebase --abort >/dev/null 2>&1 || true
    log "rebase onto origin/$BRANCH conflicted; not pushing. The next run redoes the ingest from the new origin."; return 1
  fi
  scripts/check-vault.sh >/dev/null 2>&1 || { log "ERROR check-vault failed after the rebase; not pushing"; return 1; }
  git_net -C "$WORK" push --quiet origin "HEAD:$BRANCH"
}
not_pushed() {  # explain the failure, leave the clone for the next run to discard
  if [[ -n "$LAST_KIND" ]]; then report_git_failure "push" || true; fi
  log "not pushed; the next run starts clean"; exit 1
}
if ! publish; then
  if [[ "$LAST_KIND" == "rejected" ]]; then
    log "push rejected (origin moved); retrying once"
    publish || not_pushed
  else
    not_pushed
  fi
fi
log "pushed; Obsidian Git will pull it into your vault"
log "done"
