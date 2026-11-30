#!/bin/bash
# Run as ./scripts/build-index.sh (or bash scripts/build-index.sh), never with `source` or `.`:
# sourcing runs its exit/set -e in your own shell and closes the Terminal window.
(return 0 2>/dev/null) && { echo "Don't source this; run it as ./scripts/build-index.sh" >&2; return 1; }
# Rebuild the local search index (.search/vault.db, gitignored) from wiki/ and raw/.
# Safe to run any time; scripts/search.sh also rebuilds automatically when files changed.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v python3 >/dev/null 2>&1 || { echo "python3 not found: run scripts/check-tools.sh" >&2; exit 2; }
python3 scripts/lib/vault_index.py build
