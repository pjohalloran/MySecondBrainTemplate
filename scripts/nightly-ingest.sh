#!/bin/bash
# Run as ./scripts/nightly-ingest.sh (or bash scripts/nightly-ingest.sh), never with `source` or `.`:
# sourcing runs its exit/set -e in your own shell and closes the Terminal window.
(return 0 2>/dev/null) && { echo "Don't source this; run it as ./scripts/nightly-ingest.sh" >&2; return 1; }
# Scheduled ingest (despite the name, runs whenever launchd fires it): pull -> agent ingests new raw/ files -> safety checks -> commit -> push.
# Scheduled by launchd (see README.md, "Scheduled ingest"). Safe to run when nothing is new.
#
# Options (environment variables):
#   AGENT=claude|codex   which CLI does the ingest (default: claude)
#   DRY_RUN=1            report what would happen; no pull, no agent, no commit, no push
#   NO_PUSH=1            commit locally but don't push
#
# Exit codes: 0 = done or nothing to do, 1 = stopped for safety (see log), 2 = setup problem.
# On any safety stop the agent's edits are left uncommitted for you to inspect;
# the next run skips (dirty tree) until you commit or discard them.
set -euo pipefail

# launchd gives a minimal PATH. Append the usual install locations (your own PATH still wins when run by hand).
export PATH="$PATH:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin"

VAULT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$VAULT"
AGENT="${AGENT:-claude}"
DRY_RUN="${DRY_RUN:-0}"
NO_PUSH="${NO_PUSH:-0}"
log() { echo "$(date '+%F %T') $*"; }
git() { command git -c core.quotePath=false "$@"; }

# --- Preconditions -----------------------------------------------------------
case "$AGENT" in
  claude|codex) ;;
  *) log "ERROR unknown AGENT=$AGENT (use claude or codex)"; exit 2 ;;
esac
if ! command -v "$AGENT" >/dev/null 2>&1; then
  log "ERROR '$AGENT' not found on PATH ($PATH). Add its folder to PATH in the launchd plist."; exit 2
fi

# Skip if git is busy (e.g. Obsidian Git mid-sync)
if [[ -e .git/index.lock ]]; then log "git busy (index.lock), skipping"; exit 0; fi

# One run at a time. A lock older than 6 hours is left over from a crashed run, so clear it.
LOCK=".git/nightly-ingest.lock"
if [[ -d "$LOCK" && -n "$(find "$LOCK" -maxdepth 0 -mmin +360 2>/dev/null)" ]]; then
  log "removing stale lock from a crashed run"; rmdir "$LOCK" 2>/dev/null || true
fi
mkdir "$LOCK" 2>/dev/null || { log "already running, skipping"; exit 0; }
trap 'rmdir "$LOCK" 2>/dev/null || true' EXIT

# Don't run on top of the owner's uncommitted work. New, untracked clips in raw/ are fine:
# they are what this job is for (Obsidian Git may not have committed them yet).
DIRTY="$(git status --porcelain | grep -vE '^\?\? "?raw/' || true)"
if [[ -n "$DIRTY" ]]; then
  log "working tree not clean, skipping (commit or stash first):"; echo "$DIRTY" | sed 's/^/    /'; exit 0
fi

push_pending() {
  [[ "$NO_PUSH" == "1" ]] && return 0
  local ahead
  ahead="$(git rev-list --count '@{u}..HEAD' 2>/dev/null || echo 0)"
  if [[ "$ahead" -gt 0 ]]; then
    if git push; then log "pushed $ahead commit(s)"; else log "push failed; the commit is safe locally and the next run retries"; return 1; fi
  fi
}

# --- Pull ----------------------------------------------------------------------
if [[ "$DRY_RUN" == "1" ]]; then
  log "DRY_RUN: skipping pull"
else
  # Right after wake or login the network may not be up yet: retry the fetch for ~3 minutes.
  tries=0
  until git fetch --quiet; do
    tries=$((tries + 1))
    if [[ "$tries" -ge 6 ]]; then log "no network (fetch failed $tries times), skipping"; exit 0; fi
    log "fetch failed, retrying in 30s"; sleep 30
  done
  log "pulling"
  if ! git pull --rebase; then
    log "pull failed, aborting rebase and skipping"
    git rebase --abort 2>/dev/null || true
    exit 1
  fi
fi

# --- Anything new? -------------------------------------------------------------
# A raw file is ingested once its path appears in some wiki/sources page's `raw:` frontmatter.
# (-F fixed string, so filenames with spaces, brackets or % match literally)
NEW_FILES=""
while IFS= read -r -d '' f; do
  [[ "$(basename "$f")" == "README.md" ]] && continue
  if ! grep -rqF -- "\"$f\"" wiki/sources/ 2>/dev/null; then NEW_FILES="$NEW_FILES$f"$'\n'; fi
done < <(find raw -type f -name '*.md' -print0)

if [[ -z "$NEW_FILES" ]]; then
  log "no new raw files, nothing to ingest"
  [[ "$DRY_RUN" == "1" ]] || push_pending
  exit 0
fi
log "new raw files:"; printf '%s' "$NEW_FILES" | sed 's/^/    /'

if [[ "$DRY_RUN" == "1" ]]; then
  log "DRY_RUN: would run $AGENT ($("$AGENT" --version 2>/dev/null | head -1 || echo 'version unknown')), then check, commit and push. Stopping here."
  exit 0
fi

# --- Ingest ----------------------------------------------------------------------
UNTRACKED_BEFORE="$(git ls-files --others --exclude-standard -- raw)"
PROMPT="Read every file in .ai/rules/, then follow .ai/skills/ingest/SKILL.md for the new files in raw/ listed below. Only create or edit files under wiki/. Do not run any git commands (skip the skill's pull and commit steps); this script handles git. New files:
$NEW_FILES"

log "ingesting with $AGENT"
case "$AGENT" in
  claude)
    # acceptEdits + an explicit tool list: file tools and the vault's read-only check/search scripts.
    # No other shell commands, no web.
    claude -p "$PROMPT" --permission-mode acceptEdits \
      --allowedTools "Read" "Glob" "Grep" "Edit" "Write" \
        "Bash(scripts/search.sh:*)" "Bash(scripts/check-vault.sh)" "Bash(scripts/build-index.sh)" ;;
  codex)
    # Headless Codex: workspace-write sandbox (edits only inside the vault, no network)
    # and approval_policy "never" so it never waits for a prompt. Codex reads AGENTS.md
    # itself, and lists .agents/skills natively if scripts/link-agents.sh has been run.
    codex exec --cd "$VAULT" --sandbox workspace-write -c 'approval_policy="never"' "$PROMPT" ;;
esac

# --- Safety checks before committing ---------------------------------------------
STOP=0
# raw/ is immutable: no edits to tracked raw files, no new raw files from the agent
if [[ -n "$(git status --porcelain -- raw | grep -vE '^\?\?' || true)" ]]; then
  log "ERROR raw/ was modified"; STOP=1
fi
if [[ "$(git ls-files --others --exclude-standard -- raw)" != "$UNTRACKED_BEFORE" ]]; then
  log "ERROR the agent created files in raw/"; STOP=1
fi
# The agent may only touch wiki/
OUTSIDE="$(git status --porcelain | grep -vE '^.. "?(wiki|raw)/' || true)"
if [[ -n "$OUTSIDE" ]]; then
  log "ERROR changes outside wiki/:"; echo "$OUTSIDE" | sed 's/^/    /'; STOP=1
fi
if ! scripts/check-vault.sh; then STOP=1; fi
if [[ "$STOP" -ne 0 ]]; then
  log "not committing; inspect with: git status && git diff"; exit 1
fi

# --- Commit and push -------------------------------------------------------------
if [[ -n "$(git status --porcelain)" ]]; then
  git add -- wiki raw
  git commit -q -m "Nightly ingest $(date +%F)"
  log "committed"
else
  log "agent made no changes"
fi
push_pending
# Refresh the local search index (gitignored). Not fatal: search.sh rebuilds on demand anyway.
scripts/build-index.sh >/dev/null 2>&1 || log "note: search index not rebuilt (run scripts/check-tools.sh)"
log "done"
