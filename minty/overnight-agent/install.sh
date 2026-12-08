#!/usr/bin/env bash
# Installs (or updates) the overnight agent on Minty from this folder.
# Run it as yourself, from a Nix-forge clone on Minty:
#   bash minty/overnight-agent/install.sh
# It asks for your password once, through pkexec, for the system timer.
set -euo pipefail

src="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
lib="$HOME/.local/lib/overnight-agent"
conf="$HOME/.config/overnight-agent"
user="$(id -un)"

echo "== your files"
mkdir -p "$lib" "$conf/qwen-home" "$HOME/.config/systemd/user" "$HOME/overnight/logs" "$HOME/overnight/work"
install -m 0755 "$src/overnight-agent.sh" "$lib/overnight-agent.sh"
rm -rf "$lib/prompts"
cp -r "$src/prompts" "$lib/prompts"
# The agent's own skill: a copy for the night script (it goes into every task
# prompt), and a link so daytime Qwen Code can load it too.
skill="$(cd "$src/../../agent-skills/skills/overnight-agent" && pwd)"
install -m 0644 "$skill/SKILL.md" "$lib/SKILL.md"
mkdir -p "$HOME/.qwen/skills"
if [[ "$(readlink -f "$HOME/.qwen/skills/overnight-agent")" != "$skill" ]]; then
  ln -sfnT "$skill" "$HOME/.qwen/skills/overnight-agent"
fi
install -m 0644 "$src/qwen-home/settings.json" "$conf/qwen-home/settings.json"
# Phone tests on the desktop's emulator (and the Fold, when plugged in): the
# phone-tools command. It uses the phone-tools key ~/.ssh/overnight-phone,
# which the desktop only lets start the phone tools. The rules for using it
# are the android-tooling skill (linked by minty/agent-skills/link-skills.sh).
mkdir -p "$HOME/.local/bin"
install -m 0755 "$src/phone-tools.sh" "$HOME/.local/bin/phone-tools"
# Riley's own rules and skills, shared with daytime Qwen Code (links, so an
# edit in ~/.qwen shows up here too).
for item in QWEN.md skills; do
  if [[ -e "$HOME/.qwen/$item" ]]; then
    ln -sfn "$HOME/.qwen/$item" "$conf/qwen-home/$item"
  fi
done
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
[[ -r "$HOME/.qwen/skills/overnight-agent/SKILL.md" ]] && echo "OK   skill ~/.qwen/skills/overnight-agent" || echo "MISS skill link ~/.qwen/skills/overnight-agent"
[[ -r "$HOME/.ssh/overnight-phone" ]] && echo "OK   phone-tools key ~/.ssh/overnight-phone" || echo "MISS phone-tools key ~/.ssh/overnight-phone"
if [[ -r "$HOME/.ssh/overnight-phone" ]]; then
  if out="$("$HOME/.local/bin/phone-tools" devices 2>&1)"; then
    echo "OK   phone-tools reaches the desktop: $(echo "$out" | sed -n '2,$p' | grep -c . ) device(s)"
  else
    echo "MISS phone-tools cannot reach the desktop: $(echo "$out" | tail -n1)"
  fi
fi
systemctl list-timers overnight-agent-wake.timer --no-pager | head -2 || true # head closes the pipe early; not a failure
echo "RESULT: installed. Test with: $lib/overnight-agent.sh --check"
