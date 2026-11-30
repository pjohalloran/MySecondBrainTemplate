#!/bin/bash
# Run as ./scripts/schedule.sh <command> (or bash scripts/schedule.sh <command>), never with `source` or `.`:
# sourcing runs its exit in your own shell and closes the Terminal window.
(return 0 2>/dev/null) && { echo "Don't source this; run it as ./scripts/schedule.sh <command>" >&2; return 1; }
# Install, remove or check the macOS launchd job that runs scripts/nightly-ingest.sh once a day and at login.
#
#   ./scripts/schedule.sh install [--hour H] [--minute M] [--agent claude|codex] [--yes] [--dry-run]
#   ./scripts/schedule.sh uninstall [--yes] [--dry-run]
#   ./scripts/schedule.sh status
#
# install    fills in scripts/launchd/scheduled-ingest.plist, writes it to ~/Library/LaunchAgents and loads it.
#            Running it again replaces the earlier install cleanly (use it to change the time or agent).
# uninstall  unloads the job and deletes only the plist this script wrote. Logs and the ingest cache are left alone.
# status     says whether it is installed and loaded, the schedule, and the last lines of the log.
# --dry-run  prints exactly what would happen and changes nothing (works on any OS).
# --yes      skips the confirmation question.
# Defaults: 09:00, agent claude. The job also runs once when it is loaded and at every login.
set -euo pipefail

usage() { sed -n '/^# Install, remove or check/,/^# Defaults:/p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "ERROR: $*" >&2; exit 2; }

CMD="${1:-}"; [[ $# -gt 0 ]] && shift
HOUR=9; MINUTE=0; AGENT=claude; YES=0; DRY=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --hour)    HOUR="${2:-}"; shift 2 ;;
    --minute)  MINUTE="${2:-}"; shift 2 ;;
    --agent)   AGENT="${2:-}"; shift 2 ;;
    --yes|-y)  YES=1; shift ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1 (see --help)" ;;
  esac
done
case "$CMD" in install|uninstall|status) ;; ""|-h|--help|help) usage; exit 0 ;; *) die "unknown command: $CMD (install, uninstall or status)" ;; esac

VAULT="$(cd "$(dirname "$0")/.." && pwd)"
NAME="$(basename "$VAULT" | tr -cs 'A-Za-z0-9.-' '-' | sed 's/^-*//; s/-*$//')"
[[ -n "$NAME" ]] || NAME="vault"
LABEL="local.$NAME.ingest"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/$NAME-ingest.log"
TEMPLATE="$VAULT/scripts/launchd/scheduled-ingest.plist"
INGEST="$VAULT/scripts/nightly-ingest.sh"
DOMAIN="gui/$(id -u)"
TMP=""

if [[ "$(uname -s)" != "Darwin" && "$DRY" != "1" && "$CMD" != "status" ]]; then
  die "launchd is macOS only. On Linux run scripts/nightly-ingest.sh from cron or a systemd timer. (--dry-run works anywhere.)"
fi

loaded() { command -v launchctl >/dev/null 2>&1 && launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; }
confirm() {
  [[ "$YES" == "1" ]] && return 0
  if [[ ! -t 0 ]]; then echo "Not a terminal, so I can't ask. Re-run with --yes to proceed." >&2; return 1; fi
  local a; read -r -p "Proceed? [y/N] " a; [[ "$a" == "y" || "$a" == "Y" ]]
}

# ---------------------------------------------------------------------------------------------
cmd_status() {
  echo "Job:        $LABEL"
  echo "Plist:      $PLIST $([[ -f "$PLIST" ]] && echo '(exists)' || echo '(not installed)')"
  if [[ "$(uname -s)" != "Darwin" ]]; then echo "Loaded:     n/a (not macOS)"; return 0; fi
  if loaded; then
    echo "Loaded:     yes"
    launchctl print "$DOMAIN/$LABEL" 2>/dev/null | grep -E '^\s*(state|runs|last exit code|pid) =' | sed 's/^\s*/            /' || true
  else
    echo "Loaded:     no"
  fi
  if [[ -f "$PLIST" && -x /usr/libexec/PlistBuddy ]]; then
    h="$(/usr/libexec/PlistBuddy -c 'Print :StartCalendarInterval:Hour' "$PLIST" 2>/dev/null || echo '?')"
    m="$(/usr/libexec/PlistBuddy -c 'Print :StartCalendarInterval:Minute' "$PLIST" 2>/dev/null || echo '?')"
    a="$(/usr/libexec/PlistBuddy -c 'Print :EnvironmentVariables:AGENT' "$PLIST" 2>/dev/null || echo '?')"
    printf 'Schedule:   daily at %02d:%02d and at login, agent %s\n' "$((10#$h))" "$((10#$m))" "$a" 2>/dev/null || echo "Schedule:   (could not read)"
  fi
  if [[ -f "$LOG" ]]; then echo "Log:        $LOG (last lines)"; tail -n 8 "$LOG" | sed 's/^/            /'; else echo "Log:        $LOG (none yet)"; fi
}

# ---------------------------------------------------------------------------------------------
render_plist() {  # $1 = output file
  local v
  for v in "$HOME" "$VAULT"; do
    case "$v" in *'|'*|*'&'*|*'\'*|*'<'*|*'>'*|*$'\n'*) die "the path '$v' contains a character (| & \\ < >) this script can't put in a plist safely" ;; esac
  done
  sed -e "s|__HOME__|$HOME|g" -e "s|__VAULT__|$VAULT|g" -e "s|__NAME__|$NAME|g" \
      -e "s|__AGENT__|$AGENT|g" -e "s|__HOUR__|$((10#$HOUR))|g" -e "s|__MINUTE__|$((10#$MINUTE))|g" "$TEMPLATE" > "$1"
  if sed -n '/-->/,$p' "$1" | grep -q '__[A-Z][A-Z]*__'; then die "unfilled placeholder left in the plist"; fi
  if command -v plutil >/dev/null 2>&1; then plutil -lint "$1" >/dev/null || die "the generated plist is not valid"
  else python3 -c 'import plistlib,sys; plistlib.load(open(sys.argv[1],"rb"))' "$1" || die "the generated plist is not valid"; fi
}

cmd_install() {
  [[ -f "$INGEST" ]]   || die "$INGEST is missing"
  [[ -f "$TEMPLATE" ]] || die "$TEMPLATE is missing"
  [[ "$HOUR" =~ ^[0-9]{1,2}$ && "$((10#$HOUR))" -le 23 ]]     || die "--hour must be 0-23"
  [[ "$MINUTE" =~ ^[0-9]{1,2}$ && "$((10#$MINUTE))" -le 59 ]] || die "--minute must be 0-59"
  case "$AGENT" in claude|codex) ;; *) die "--agent must be claude or codex" ;; esac

  TMP="$(mktemp)"; trap 'rm -f "$TMP"' EXIT
  render_plist "$TMP"

  local agent_path; agent_path="$(PATH="$PATH:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin" command -v "$AGENT" || true)"
  echo "This will install the scheduled ingest for the vault at:"
  echo "  $VAULT"
  echo
  echo "  1. write $PLIST"
  printf '     (runs %s daily at %02d:%02d, at login, and once right now when loaded; agent: %s)\n' "scripts/nightly-ingest.sh" "$((10#$HOUR))" "$((10#$MINUTE))" "$AGENT"
  if loaded || [[ -f "$PLIST" ]]; then echo "     (an existing install of this job is replaced: unloaded first, then reloaded)"; fi
  echo "  2. load it with: launchctl bootstrap $DOMAIN \"$PLIST\""
  echo "  3. logs go to $LOG"
  echo
  echo "It works in a throwaway clone of origin, never in this folder. Nothing else is created or deleted."
  [[ -n "$agent_path" ]] || echo "WARNING: '$AGENT' was not found on PATH or in ~/.local/bin, /opt/homebrew/bin, /usr/local/bin; the job will fail until it is installed."
  command git -C "$VAULT" config --get remote.origin.url >/dev/null 2>&1 || echo "WARNING: this vault has no 'origin' remote; the job needs one."
  echo "HINT: before scheduling, try it by hand so the agent is logged in and macOS prompts are approved:"
  echo "        DRY_RUN=1 ./scripts/nightly-ingest.sh     (lists what it would ingest, changes nothing)"
  echo "        NO_PUSH=1 ./scripts/nightly-ingest.sh     (real ingest, nothing pushed)"
  echo

  if [[ "$DRY" == "1" ]]; then echo "--dry-run: the plist renders and validates. Nothing was changed."; return 0; fi
  confirm || { echo "Cancelled. Nothing was changed."; return 1; }

  mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
  if loaded; then launchctl bootout "$DOMAIN/$LABEL" || die "could not unload the existing job; try: launchctl bootout $DOMAIN/$LABEL"; fi
  cp "$TMP" "$PLIST"; chmod 644 "$PLIST"
  if ! launchctl bootstrap "$DOMAIN" "$PLIST"; then
    echo "ERROR: launchctl bootstrap failed. The plist is at $PLIST; try again with: launchctl bootstrap $DOMAIN \"$PLIST\"" >&2; exit 1
  fi
  echo "Installed and loaded $LABEL. It is running once now; watch it with: tail -f \"$LOG\""
  echo "Check later with ./scripts/schedule.sh status, remove with ./scripts/schedule.sh uninstall."
}

cmd_uninstall() {
  echo "This will remove the scheduled ingest for the vault at $VAULT:"
  if loaded; then echo "  1. unload it: launchctl bootout $DOMAIN/$LABEL"; else echo "  1. (not loaded, nothing to unload)"; fi
  if [[ -f "$PLIST" ]]; then echo "  2. delete $PLIST"; else echo "  2. (no plist at $PLIST, nothing to delete)"; fi
  echo "The log ($LOG) and the ingest cache folder are left alone; delete them yourself if you like."
  echo
  if [[ "$DRY" == "1" ]]; then echo "--dry-run: nothing was changed."; return 0; fi
  if ! loaded && [[ ! -f "$PLIST" ]]; then echo "Nothing is installed."; return 0; fi
  confirm || { echo "Cancelled. Nothing was changed."; return 1; }
  if loaded; then launchctl bootout "$DOMAIN/$LABEL" || die "could not unload the job; try: launchctl bootout $DOMAIN/$LABEL"; fi
  if [[ -f "$PLIST" ]]; then
    grep -q "<string>$LABEL</string>" "$PLIST" || die "$PLIST is not this script's plist (label differs); leaving it alone"
    rm -f -- "$PLIST"
  fi
  echo "Removed $LABEL."
}

case "$CMD" in install) cmd_install ;; uninstall) cmd_uninstall ;; status) cmd_status ;; esac
