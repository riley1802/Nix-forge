#!/usr/bin/env bash
# NOT USABLE since Dec 21 2026: the desktop half (OpenHands) was removed from
# Nix-forge, so this stops at the start key. See docs/guides/overnight-agent.md.
# To (re)install only phone-tools, which daytime agents still use:
#   install -m 0755 minty/overnight-agent/phone-tools.sh ~/.local/bin/phone-tools
#
# Installs (or updates) Minty's part of the night from this folder: the 2 AM
# wake, and the signal that tells the desktop to start the work.
# Run it as yourself, from a Nix-forge clone on Minty:
#   bash minty/overnight-agent/install.sh
# It asks for your password once, through pkexec, for the system timer.
# Until the desktop accepts Minty's start key it changes nothing but the key.
set -euo pipefail

src="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
lib="$HOME/.local/lib/overnight-agent"
conf="$HOME/.config/overnight-agent"
key="$HOME/.ssh/overnight-start"
desktop="rileyt@nixos.taile9f484.ts.net"
user="$(id -un)"

echo "== start key"
mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
[[ -e "$key" ]] || ssh-keygen -q -t ed25519 -N "" -C overnight-start -f "$key"
if ! ssh -F /dev/null -i "$key" -o IdentitiesOnly=yes -o BatchMode=yes \
  -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15 "$desktop" status >/dev/null; then
  echo
  echo "The desktop does not accept Minty's start key. Its half of the overnight"
  echo "agent (OpenHands) was removed from Nix-forge on Dec 21 2026."
  echo "See docs/guides/overnight-agent.md, \"Bring it back\"."
  echo
  echo "RESULT: nothing else changed. There is no desktop half to install for."
  exit 1
fi
echo "OK   the desktop accepts it"

echo "== your files"
mkdir -p "$lib" "$conf" "$HOME/.config/systemd/user" "$HOME/.local/bin"
install -m 0755 "$src/overnight-trigger.sh" "$lib/overnight-trigger.sh"
# Phone tests on the desktop's emulator (and the Fold) for daytime agents here.
install -m 0755 "$src/phone-tools.sh" "$HOME/.local/bin/phone-tools"
[[ -e "$conf/agent.env" ]] || install -m 0644 "$src/agent.env.example" "$conf/agent.env"
install -m 0644 "$src/systemd/overnight-agent.service" "$HOME/.config/systemd/user/overnight-agent.service"
systemctl --user daemon-reload
echo "OK   $lib, $conf, user unit overnight-agent.service"

echo "== system timer (asks for your password)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
sed "s/@USER@/$user/" "$src/systemd/overnight-agent-wake.service" >"$tmp/overnight-agent-wake.service"
# shellcheck disable=SC2016 # expanded by the inner bash, from its arguments
pkexec bash -c '
  set -e
  install -d /usr/local/lib/overnight-agent
  install -m 0755 "$1/overnight-agent-wake.sh" /usr/local/lib/overnight-agent/overnight-agent-wake.sh
  install -m 0644 "$2/overnight-agent-wake.service" /etc/systemd/system/overnight-agent-wake.service
  install -m 0644 "$1/systemd/overnight-agent-wake.timer" /etc/systemd/system/overnight-agent-wake.timer
  loginctl enable-linger "$3"
  systemctl daemon-reload
  systemctl enable --now overnight-agent-wake.timer
' _ "$src" "$tmp" "$user"
echo "OK   overnight-agent-wake.timer enabled"

echo "== checks"
command -v xprintidle >/dev/null && echo "OK   xprintidle" || echo "MISS xprintidle (pkexec apt install xprintidle)"
[[ -s "$conf/ntfy-token" ]] && echo "OK   ntfy token" || echo "MISS ntfy token at $conf/ntfy-token"
systemctl list-timers overnight-agent-wake.timer --no-pager | head -2 || true # head closes the pipe early; not a failure
echo "RESULT: installed. The night now runs on the desktop."
