#!/bin/bash
# Run as ./scripts/lock-raw.sh (or bash scripts/lock-raw.sh), never with `source` or `.`.
(return 0 2>/dev/null) && { echo "Don't source this; run it as ./scripts/lock-raw.sh" >&2; return 1; }
# Make every existing file in raw/ read-only (chmod a-w), so an accidental edit in Obsidian or an editor fails
# instead of being auto-committed and tripping scripts/check-vault.sh. New clips are unaffected (the folder stays
# writable) and git does not track the write bit. Run it now and then, for example after a batch of clips; to edit a
# raw file on purpose, `chmod u+w` it first and follow the allowlist procedure in scripts/raw-allowlist.txt.
set -euo pipefail
cd "$(dirname "$0")/.."
n=0
while IFS= read -r -d '' f; do
  [[ "$(basename "$f")" == "README.md" && "$(dirname "$f")" == "raw" ]] && continue
  [[ -w "$f" ]] && { chmod a-w "$f"; n=$((n + 1)); }
done < <(find raw -type f -print0)
echo "locked $n raw file(s) read-only"
