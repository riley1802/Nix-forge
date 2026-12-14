#!/usr/bin/env bash
# phone-tools: the overnight agent's way to the Android test tools on the
# NixOS desktop. It signs in with the phone-tools key (~/.ssh/overnight-phone),
# which the desktop only lets run android-remote-gate, so these are the only
# things it can do there:
#   phone-tools devices                  what is connected (emulator, Fold)
#   phone-tools emu start|stop|status    the headless test emulator
#   phone-tools emu reset                delete the emulator (stop it first)
#   phone-tools put-apk PATH/TO/app.apk  copy an APK over; prints its path on the desktop
#   phone-tools logcat SERIAL [crash]    recent log lines, or the crash log
# The mobile and maestro MCP servers go the same way (qwen-home/settings.json).
# Installed to ~/.local/bin/phone-tools by install.sh.
# The night copy of OpenHands has it in its image as well
# (modules/services/openhands/night-image).
set -euo pipefail

: "${PHONE_HOST:=rileyt@nixos.taile9f484.ts.net}"
: "${PHONE_KEY:=$HOME/.ssh/overnight-phone}"

[[ -r "$PHONE_KEY" ]] || {
  echo "phone-tools: no key at $PHONE_KEY" >&2
  exit 1
}

ssh_gate() {
  # IdentitiesOnly: offer this key only, never the laptop's full login key.
  ssh -i "$PHONE_KEY" -o IdentitiesOnly=yes -o BatchMode=yes \
    -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15 \
    -o ServerAliveInterval=30 "$PHONE_HOST" "$@"
}

if [[ "${1:-}" == "put-apk" ]]; then
  [[ $# -eq 2 && -f "$2" ]] || {
    echo "usage: phone-tools put-apk PATH/TO/app.apk" >&2
    exit 2
  }
  name="$(basename "$2")"
  ssh_gate put-apk "$name" <"$2"
  exit
fi

[[ $# -gt 0 ]] || set -- help
ssh_gate "$@" </dev/null
