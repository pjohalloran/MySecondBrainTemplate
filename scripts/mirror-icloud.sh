#!/bin/bash
# Run as ./scripts/mirror-icloud.sh (or bash scripts/mirror-icloud.sh), never with `source` or `.`:
# sourcing runs its exit/set -e in your own shell and closes the Terminal window.
(return 0 2>/dev/null) && { echo "Don't source this; run it as ./scripts/mirror-icloud.sh" >&2; return 1; }
# Two-way mirror between this vault (the git repo folder, which stays the master) and a vault folder in iCloud Drive
# that Obsidian on the iPhone opens. Dry run by default; nothing changes without --apply.
#   ./scripts/mirror-icloud.sh                 dry run: list what would be copied, conflicts, deletions
#   ./scripts/mirror-icloud.sh --apply         do it
#   ./scripts/mirror-icloud.sh -v              list every file
#   ./scripts/mirror-icloud.sh --mirror DIR    use another iCloud vault folder
# Settings (environment or scripts/vault.conf): MIRROR_DIR (default ~/Library/Mobile Documents/iCloud~md~obsidian/
# Documents/mysecondbrainmirror), MIRROR_INCLUDE (default "raw wiki inbox docs .obsidian README.md").
# Rules (details in scripts/lib/mirror_icloud.py): changed on one side is copied across; changed on both is a
# conflict, the repo wins and the phone's copy is kept outside both trees; deletions are never propagated; the phone
# may add files to raw/ but never edit existing ones. Exit codes: 0 done, 2 setup problem, 3 conflict or raw edit to review.
set -euo pipefail
cd "$(dirname "$0")/.."
export PYTHONDONTWRITEBYTECODE=1
command -v python3 >/dev/null 2>&1 || { echo "python3 not found: run scripts/check-tools.sh" >&2; exit 2; }
exec python3 scripts/lib/mirror_icloud.py "$@"
