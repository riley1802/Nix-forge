#!/usr/bin/env bash
# Minty's part of the night, run by overnight-agent.service: wait until Minty
# is idle, tell the desktop to start the night's work, and stay until it is
# done, so the sleep lock keeps Minty (and Qwen4 on it) awake.
# The work itself ran on the desktop (OpenHands), removed Dec 21 2026: see
# docs/guides/overnight-agent.md.
#
# Settings (optional): ~/.config/overnight-agent/agent.env
#   OVERNIGHT_SKIP_IDLE=1 overnight-trigger.sh   skip the idle wait (testing)
set -uo pipefail

conf="${OVERNIGHT_CONF:-$HOME/.config/overnight-agent/agent.env}"
# shellcheck source=/dev/null
[[ -r "$conf" ]] && . "$conf"

: "${DESKTOP:=rileyt@nixos.taile9f484.ts.net}"
: "${START_KEY:=$HOME/.ssh/overnight-start}"
: "${STOP_AT:=08:00}"
: "${IDLE_MINUTES:=30}"
: "${POLL_SECONDS:=60}"
# Status checks in a row the desktop may miss (a rebuild or a short reboot).
: "${LOST_LIMIT:=30}"
: "${NTFY_URL:=https://nixos.taile9f484.ts.net:2586}"
: "${NTFY_TOPIC:=overnight}"
: "${NTFY_TOKEN_FILE:=$HOME/.config/overnight-agent/ntfy-token}"

runtime="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
woke_flag="$runtime/overnight-agent.woke"

log() { echo "$(date +%T) $*"; }
now() { date +%s; }
stop_epoch="$(date -d "today $STOP_AT" +%s)"
# Started by hand after 8 AM: give it until 8 AM tomorrow.
(($(now) >= stop_epoch)) && stop_epoch="$(date -d "tomorrow $STOP_AT" +%s)"

ntfy() { # title, message
  local token
  token="$(tr -d '\r\n' 2>/dev/null <"$NTFY_TOKEN_FILE")"
  [[ -n "$token" ]] || { log "ntfy: no token at $NTFY_TOKEN_FILE"; return 0; }
  printf 'header = "Authorization: Bearer %s"\n' "$token" |
    curl -fsS -m 30 -K - -H "Title: $1" -d "$2" "$NTFY_URL/$NTFY_TOPIC" >/dev/null ||
    log "ntfy: could not post"
}

# The desktop lets this key run overnight-gate and nothing else.
desktop() {
  # -F /dev/null: no other key from ~/.ssh/config may be offered.
  ssh -F /dev/null -i "$START_KEY" -o IdentitiesOnly=yes -o BatchMode=yes \
    -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15 "$DESKTOP" "$1"
}

game_running() { pgrep -f '/steamapps/common/' >/dev/null; }
is_idle() {
  game_running && return 1
  local ms
  ms="$(DISPLAY="${DISPLAY:-:0}" XAUTHORITY="${XAUTHORITY:-$HOME/.Xauthority}" xprintidle 2>/dev/null)"
  # No readable display (logged out, or the screen is not X) counts as idle.
  [[ -z "$ms" ]] && return 0
  ((ms >= IDLE_MINUTES * 60000))
}

if [[ -n "${OVERNIGHT_SKIP_IDLE:-}" ]]; then
  log "idle wait skipped (OVERNIGHT_SKIP_IDLE)"
elif [[ -e "$woke_flag" ]]; then
  log "the timer woke Minty from sleep: counts as idle"
else
  log "waiting for $IDLE_MINUTES idle minutes (no Steam game running)"
  until is_idle; do
    if (($(now) >= stop_epoch)); then
      log "Minty was never idle before $STOP_AT; no run tonight"
      exit 0
    fi
    sleep 60
  done
fi

if ! desktop start; then
  log "the desktop did not take the start signal"
  ntfy "Overnight: not started" "Minty could not reach the desktop. Is it on?"
  exit 1
fi
log "the desktop is working"

lost=0
while :; do
  sleep "$POLL_SECONDS"
  if state="$(desktop status)"; then
    lost=0
    [[ "$state" == "done" ]] && break
  else
    lost=$((lost + 1))
    if ((lost >= LOST_LIMIT)); then
      log "lost the desktop"
      ntfy "Overnight: lost the desktop" "Minty stopped hearing from the desktop during the night."
      exit 1
    fi
  fi
  # The desktop stops at 8 AM; an hour more means something is stuck.
  if (($(now) >= stop_epoch + 3600)); then
    ntfy "Overnight: still running" "The desktop's run is an hour past $STOP_AT."
    exit 1
  fi
done
log "the night is done"

# Tell the root part it may put Minty back to sleep: nobody is using it.
if is_idle; then
  : >"$runtime/overnight-agent.resuspend-ok"
fi
exit 0
