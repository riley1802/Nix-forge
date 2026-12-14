#!/usr/bin/env bash
# overnight-gate: all Minty's trigger key may do on the desktop (forced command
# in authorized_keys). "start" asks for the night's run; "status" says whether
# it is still going.
set -euo pipefail

: "${TRIGGER_DIR:=/var/lib/openhands/trigger}"

case "${SSH_ORIGINAL_COMMAND:-}" in
  start)
    # openhands-overnight.path watches for this file. Left during a run, it
    # would start another one afterwards, perhaps in the daytime.
    state="$(systemctl show openhands-overnight.service -p ActiveState --value)"
    [[ "$state" == activ* || "$state" == reloading ]] || touch "$TRIGGER_DIR/start"
    echo started
    ;;
  status)
    state="$(systemctl show openhands-overnight.service -p ActiveState --value)"
    if [[ -e "$TRIGGER_DIR/start" || "$state" == activ* || "$state" == reloading ]]; then
      echo "running"
    else
      echo "done"
    fi
    ;;
  *)
    echo "overnight-gate: only start or status" >&2
    exit 1
    ;;
esac
