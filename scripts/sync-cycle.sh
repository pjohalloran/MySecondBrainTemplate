#!/bin/bash
# Run as ./scripts/sync-cycle.sh (or bash scripts/sync-cycle.sh), never with `source` or `.`:
# sourcing runs its exit/set -e in your own shell and closes the Terminal window.
(return 0 2>/dev/null) && { echo "Don't source this; run it as ./scripts/sync-cycle.sh" >&2; return 1; }
# One phone-sync cycle, in order:
#   1. scripts/mirror-icloud.sh --apply   bring the phone's new clips, documents and edits into the repo folder
#   2. scripts/convert-inbox.sh           turn documents in inbox/ into raw/ markdown (originals to inbox/done/)
#   3. scripts/mirror-icloud.sh --apply   send the results (and anything the Mac changed) back to the phone's copy
# Obsidian Git then commits what changed; the scheduled ingest works from what is pushed. Safe to repeat. Only one
# cycle runs at a time. DRY_RUN=1 makes every step a dry run. Exit codes: 0 fine, 2 setup problem, 3 something needs a
# look (conflict, raw edit reverted, refused file name, inbox file needing review); a notification says so on macOS.
set -uo pipefail
cd "$(dirname "$0")/.."
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
STATE="${MIRROR_STATE_DIR:-$HOME/Library/Application Support/second-brain-mirror}"
mkdir -p "$STATE"
LOCK="$STATE/cycle.lock"
if [[ -d "$LOCK" && -n "$(find "$LOCK" -maxdepth 0 -mmin +60 2>/dev/null)" ]]; then rmdir "$LOCK" 2>/dev/null || true; fi
mkdir "$LOCK" 2>/dev/null || { echo "$(date '+%F %T') another sync cycle is running, skipping"; exit 0; }
trap 'rmdir "$LOCK" 2>/dev/null || true' EXIT
log() { echo "$(date '+%F %T') $*"; }
APPLY="--apply"; CONV=(); [[ "${DRY_RUN:-0}" == "1" ]] && { APPLY=""; CONV=(--dry-run); }

worst=0
step() {  # step <label> <command...>: run it, remember a "needs a look" (3), stop on a setup problem (2)
  local label="$1"; shift; log "$label"
  "$@"; local rc=$?
  case "$rc" in 0) ;; 3) worst=3 ;; *) log "ERROR $label exited $rc; stopping this cycle"; exit "$rc" ;; esac
}
step "mirror: phone -> repo"      ./scripts/mirror-icloud.sh $APPLY
step "convert inbox"              ./scripts/convert-inbox.sh ${CONV[@]+"${CONV[@]}"}
step "mirror: repo -> phone"      ./scripts/mirror-icloud.sh $APPLY
log "cycle done (exit $worst)"
# Notify at most once every 6 hours, so a file that stays flagged does not nag on every cycle.
STAMP="$STATE/last-notified"
if [[ "$worst" -eq 3 && "$(uname -s)" == "Darwin" && "${NOTIFY:-1}" == "1" ]] \
   && [[ -z "$(find "$STAMP" -mmin -360 2>/dev/null)" ]]; then
  touch "$STAMP"
  osascript -e 'display notification "Something needs a look: a sync conflict, refused file name or inbox file. Run ./scripts/mirror-icloud.sh." with title "Second Brain sync"' >/dev/null 2>&1 || true
fi
exit "$worst"
