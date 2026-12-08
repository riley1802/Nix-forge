#!/usr/bin/env bash
# Overnight agent, root part. Run by overnight-agent-wake.service at 2 AM.
# 1. Notes whether the timer just woke Minty from sleep.
# 2. Holds a sleep lock while the user service runs, so Minty stays awake.
# 3. Puts Minty back to sleep afterwards if the timer woke it and the user
#    service says nobody used Minty during the night.
set -uo pipefail

user="${OVERNIGHT_USER:?OVERNIGHT_USER is not set}"
uid="$(id -u "$user")"
rundir="/run/user/$uid"

log() { echo "overnight-agent-wake: $*"; }

if [[ ! -d "$rundir" ]]; then
  log "no user manager for $user ($rundir missing); is lingering on? Skipping tonight."
  exit 0
fi

# Did Minty just come back from sleep? The timer fires within a minute of the
# resume, so look at the last 5 minutes of this boot's journal.
woke=0
if journalctl -b --since "-5min" -o cat 2>/dev/null \
  | grep -Eq 'System returned from sleep|System resumed|PM: suspend exit'; then
  woke=1
fi
log "woke from sleep: $woke"

flag="$rundir/overnight-agent.woke"
resuspend="$rundir/overnight-agent.resuspend-ok"
rm -f "$resuspend"
if ((woke)); then
  install -o "$user" -m 0644 /dev/null "$flag"
else
  rm -f "$flag"
fi

systemd-inhibit --what=sleep:idle --mode=block \
  --who="Overnight agent" --why="Running the night's work" \
  systemctl --user -M "$user@" start --wait overnight-agent.service
rc=$?
log "user service finished, exit $rc"

rm -f "$flag"
if ((woke)) && [[ -e "$resuspend" ]]; then
  rm -f "$resuspend"
  log "putting Minty back to sleep"
  systemctl suspend
fi
exit 0
