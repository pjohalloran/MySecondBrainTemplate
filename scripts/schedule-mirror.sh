#!/bin/bash
# Run as ./scripts/schedule-mirror.sh <command> (or bash scripts/schedule-mirror.sh <command>), never with `source` or `.`:
# sourcing runs its exit in your own shell and closes the Terminal window.
(return 0 2>/dev/null) && { echo "Don't source this; run it as ./scripts/schedule-mirror.sh <command>" >&2; return 1; }
# Run scripts/sync-cycle.sh (mirror to the iCloud vault, convert the inbox, mirror back) automatically with launchd.
#
#   ./scripts/schedule-mirror.sh install [--minutes N] [--yes] [--dry-run]     default every 10 minutes and at login
#   ./scripts/schedule-mirror.sh uninstall [--yes] [--dry-run]
#   ./scripts/schedule-mirror.sh status
#
# Why a small app: macOS blocks launchd jobs (and so /bin/bash) from reading the iCloud Drive folder ("Operation not
# permitted"). Instead of giving /bin/bash Full Disk Access, install builds a tiny app, "Second Brain Mirror.app",
# in ~/Applications; launchd opens it, and it runs the sync cycle. Only that app needs permission: macOS asks once
# ("Second Brain Mirror would like to access files in your iCloud Drive") when it first runs, and you can revoke it in
# System Settings > Privacy & Security > Files & Folders. If macOS shows no prompt and the log still says "Operation
# not permitted", add the app under Full Disk Access instead.
# --dry-run prints what would happen and changes nothing (works on any OS). It writes the plist to
# ~/Library/LaunchAgents and logs to ~/Library/Logs/<vault>-mirror.log.
set -euo pipefail
die() { echo "ERROR: $*" >&2; exit 2; }
CMD="${1:-}"; [[ $# -gt 0 ]] && shift
MINUTES=10; YES=0; DRY=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --minutes) MINUTES="${2:-}"; shift 2 ;;
    --yes|-y) YES=1; shift ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) sed -n '/^# Run scripts/,/^# ~\/Library\/LaunchAgents/p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown option: $1" ;;
  esac
done
case "$CMD" in install|uninstall|status) ;; ""|-h|--help|help) sed -n '/^# Run scripts/,/^# ~\/Library\/LaunchAgents/p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; *) die "unknown command: $CMD" ;; esac
[[ "$MINUTES" =~ ^[0-9]+$ && "$MINUTES" -ge 1 ]] || die "--minutes must be a whole number of at least 1"

VAULT="$(cd "$(dirname "$0")/.." && pwd)"
NAME="$(basename "$VAULT" | tr -cs 'A-Za-z0-9.-' '-' | sed 's/^-*//; s/-*$//')"
LABEL="local.$NAME.mirror"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
APP="$HOME/Applications/Second Brain Mirror.app"
LOG="$HOME/Library/Logs/$NAME-mirror.log"
DOMAIN="gui/$(id -u)"
[[ "$(uname -s)" == "Darwin" || "$DRY" == "1" || "$CMD" == "status" ]] || die "launchd is macOS only (--dry-run works anywhere)"

xml() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }
render_plist() {
  cat <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/open</string><string>-g</string><string>-j</string><string>-W</string><string>-a</string>
    <string>$(printf '%s' "$APP" | xml)</string>
  </array>
  <key>StartInterval</key><integer>$((MINUTES * 60))</integer>
  <key>RunAtLoad</key><true/>
  <key>ProcessType</key><string>Background</string>
</dict>
</plist>
PL
}
applescript() {
  printf 'do shell script "cd %s && ./scripts/sync-cycle.sh >> %s 2>&1"' "'$VAULT'" "'$LOG'" | sed 's/"/\\"/g; s/^do shell script \\"/do shell script "/; s/\\"$/"/'
}
confirm() {
  [[ "$YES" == "1" ]] && return 0
  [[ -t 0 ]] || { echo "Not a terminal, so I can't ask. Re-run with --yes to proceed." >&2; return 1; }
  local a; read -r -p "Proceed? [y/N] " a; [[ "$a" == "y" || "$a" == "Y" ]]
}
loaded() { launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; }

case "$CMD" in
  install)
    echo "This will:"
    echo "  1. build the app  $APP  (runs: cd '$VAULT' && ./scripts/sync-cycle.sh)"
    echo "  2. write  $PLIST  (opens that app every $MINUTES minutes and at login)"
    echo "  3. load it with launchctl; logs go to $LOG"
    echo "macOS will ask once to let the app access iCloud Drive. Only that app gets the permission."
    echo; echo "--- plist ---"; render_plist
    if [[ "$DRY" == "1" ]]; then echo; echo "--dry-run: nothing was changed."; exit 0; fi
    confirm || exit 1
    command -v osacompile >/dev/null || die "osacompile not found"
    mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
    [[ -e "$APP" ]] && { loaded && launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true; mv "$APP" "$APP.old-$(date +%s)"; }
    osacompile -o "$APP" -e "$(applescript)"
    render_plist > "$PLIST"; plutil -lint "$PLIST" >/dev/null
    loaded && launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    launchctl bootstrap "$DOMAIN" "$PLIST"
    echo "installed. Watch: tail -f '$LOG'" ;;
  uninstall)
    echo "This unloads $LABEL and deletes $PLIST. The app $APP, the log and the mirror state are left alone."
    [[ "$DRY" == "1" ]] && { echo "--dry-run: nothing was changed."; exit 0; }
    confirm || exit 1
    loaded && launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    rm -f -- "$PLIST"; echo "removed" ;;
  status)
    echo "Job:    $LABEL"; echo "Plist:  $PLIST $([[ -f "$PLIST" ]] && echo '(exists)' || echo '(not installed)')"
    echo "App:    $APP $([[ -d "$APP" ]] && echo '(exists)' || echo '(not built)')"
    if [[ "$(uname -s)" == "Darwin" ]]; then echo "Loaded: $(loaded && echo yes || echo no)"; fi
    [[ -f "$LOG" ]] && { echo "Last log lines:"; tail -n 8 "$LOG" | sed 's/^/  /'; } ;;
esac
