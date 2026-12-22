#!/bin/bash
# Run as ./scripts/convert-inbox.sh (or bash scripts/convert-inbox.sh), never with `source` or `.`:
# sourcing runs its exit/set -e in your own shell and closes the Terminal window.
(return 0 2>/dev/null) && { echo "Don't source this; run it as ./scripts/convert-inbox.sh" >&2; return 1; }
# Convert documents dropped in inbox/ (PDF, Word, OpenDocument, RTF, HTML, EPUB, text) into markdown files in raw/.
#   ./scripts/convert-inbox.sh              convert what is waiting
#   ./scripts/convert-inbox.sh --dry-run    say what would happen, change nothing
# Converted originals move to inbox/done/; poor conversions (scans, garbled text, unsupported types) move to
# inbox/needs-review/ with a .reason.txt and write nothing to raw/. It only adds files to raw/, never edits or
# deletes. Needs pandoc and poppler (brew install pandoc poppler); see scripts/check-tools.sh.
# Exit codes: 0 done or nothing to do, 2 setup problem, 3 done but some file needs review.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"      # launchd gives a minimal PATH
export PYTHONDONTWRITEBYTECODE=1
command -v python3 >/dev/null 2>&1 || { echo "python3 not found: run scripts/check-tools.sh" >&2; exit 2; }
exec python3 scripts/lib/convert_inbox.py "$@"
