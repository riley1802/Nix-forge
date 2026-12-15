#!/usr/bin/env bash
# openhands-verify.service: runs verify-boundaries.sh as root after a deploy
# (started from deploy-report@, modules/core/deploy-report.nix). Riley's picks,
# Dec 15 2026:
# - During a night run it waits: it leaves $PENDING, and openhands-overnight
#   starts it again when the night ends.
# - Quiet when every check passes. Any FAIL, or a verify that cannot run,
#   goes to ntfy (topic "deploy"). Nothing on GitHub.
# - Always exits 0, so a failed check never shows as a failed unit (deploy-report
#   would count it and turn deploy/desktop red).
# The log: $LOG_DIR/latest.log (and previous.log), readable by everyone.
set -uo pipefail
: "${VERIFY_SCRIPT:?}" "${LOG_DIR:?}" "${PENDING:?}" "${ALERT_SCRIPT:?}"
night="${NIGHT_UNIT:-openhands-overnight.service}"

case "$(systemctl show -p ActiveState --value "$night" 2>/dev/null)" in
  active | activating | reloading | deactivating)
    : >"$PENDING"
    echo "openhands-verify: $night is running; verify waits until it ends"
    exit 0
    ;;
esac
rm -f "$PENDING"

mkdir -p "$LOG_DIR"
[[ -e "$LOG_DIR/latest.log" ]] && mv -f "$LOG_DIR/latest.log" "$LOG_DIR/previous.log"
# Its output goes to the journal as well as the log, errors included.
"$BASH" "$VERIFY_SCRIPT" "$LOG_DIR/latest.log"
rc=$?

summary="$(grep -E '^passed: ' "$LOG_DIR/latest.log" 2>/dev/null | tail -n 1)"
if [[ $rc -eq 0 && -n "$summary" ]]; then
  echo "openhands-verify: $summary"
  exit 0
fi

fails="$(grep -E '^FAIL ' "$LOG_DIR/latest.log" 2>/dev/null | head -n 8)"
message="${summary:-verify-boundaries.sh exited $rc without a summary}"
[[ -n "$fails" ]] && message="$message"$'\n'"$fails"
message="$message"$'\n'"log: $LOG_DIR/latest.log"
echo "openhands-verify: failed (exit $rc): $message"
"$BASH" "$ALERT_SCRIPT" "OpenHands verify failed after a deploy" "$message" ||
  echo "openhands-verify: the ntfy alert could not be sent" >&2
exit 0
