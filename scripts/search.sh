#!/bin/bash
# Run as ./scripts/search.sh (or bash scripts/search.sh), never with `source` or `.`:
# sourcing runs its exit/set -e in your own shell and closes the Terminal window.
(return 0 2>/dev/null) && { echo "Don't source this; run it as ./scripts/search.sh" >&2; return 1; }
# Search the vault. Examples:
#   scripts/search.sh spaced repetition             ranked full-text search over wiki/ and raw/
#   scripts/search.sh search "note taking" --layer wiki -n 5
#   scripts/search.sh search memory --reliability primary analysis
#   scripts/search.sh reliability                   source pages grouped by reliability
#   scripts/search.sh stale 90                      time-sensitive pages not verified for 90+ days (verified_on, else updated)
#   scripts/search.sh due 14                        pages whose review_by date is within 14 days (or past)
#   scripts/search.sh pending                       raw/ files no source page lists yet (the ingest queue)
#   scripts/search.sh tag needs-local-context
#   scripts/search.sh links example-concept         backlinks
#   scripts/search.sh orphans
#   scripts/search.sh sql "SELECT type, count(*) FROM docs GROUP BY type"
#   scripts/search.sh status
# Uses SQLite FTS5 via python3. If that's unavailable, plain searches fall back to ripgrep.
set -uo pipefail
cd "$(dirname "$0")/.."

fallback_rg() {
  local q="$*"
  if ! command -v rg >/dev/null 2>&1; then
    echo "Neither SQLite FTS5 nor ripgrep is available. Run scripts/check-tools.sh." >&2; exit 2
  fi
  echo "(SQLite index unavailable; ripgrep fallback: files ranked by match count)" >&2
  local args=() w
  for w in $q; do args+=(-e "$w"); done
  rg -i -F --count-matches "${args[@]}" wiki raw 2>/dev/null | sort -t: -k2 -nr | head -20
}

if ! command -v python3 >/dev/null 2>&1; then fallback_rg "$@"; exit $?; fi
python3 scripts/lib/vault_index.py "$@"
rc=$?
case "${1:-}" in
  stale|due|pending|reliability|tag|links|orphans|sql|status|build|-h|--help|"") exit $rc ;;
esac
# 3 = SQLite FTS5 unavailable: fall back to ripgrep for plain searches
if [[ $rc -eq 3 ]]; then
  [[ "${1:-}" == "search" ]] && shift
  words=(); for w in "$@"; do [[ "$w" == -* ]] && break; words+=("$w"); done
  fallback_rg "${words[*]:-}"; exit $?
fi
exit $rc
