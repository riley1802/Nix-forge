#!/usr/bin/env bash
# Installs (or updates) qwen serve on Minty from this folder, so the Fold can
# use Qwen Code over Tailscale. Run it as yourself, from a Nix-forge clone:
#   bash minty/qwen-serve/install.sh
# It asks for your password once, through pkexec, for the certificate timer.
set -euo pipefail

src="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
lib="$HOME/.local/lib/qwen-serve"
conf="$HOME/.config/qwen-serve"
user="$(id -un)"

echo "== your files"
mkdir -p "$lib" "$conf" "$HOME/.config/systemd/user"
chmod 700 "$conf"
install -m 0755 "$src/qwen-serve.sh" "$lib/qwen-serve.sh"
[[ -e "$conf/qwen-serve.env" ]] || install -m 0644 "$src/qwen-serve.env.example" "$conf/qwen-serve.env"
# shellcheck disable=SC1091
. "$conf/qwen-serve.env"
host="${QWEN_SERVE_HOST:-rileys-minty.taile9f484.ts.net}"
port="${QWEN_SERVE_PORT:-4170}"
if [[ ! -s "$conf/token" ]]; then
  (umask 077 && head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' >"$conf/token")
  echo "OK   new token in $conf/token"
else
  echo "OK   keeping the token in $conf/token"
fi
chmod 600 "$conf/token"
install -m 0644 "$src/systemd/qwen-serve.service" "$HOME/.config/systemd/user/qwen-serve.service"
systemctl --user daemon-reload
echo "OK   $lib, $conf, user unit qwen-serve.service"

echo "== approval mode"
# Your pick: Auto (Qwen4 checks risky commands itself). It goes in your shared
# ~/.qwen/settings.json, so terminal Qwen Code uses it too. Only
# tools.approvalMode changes; a copy of the old file is kept as .bak.
qs="$HOME/.qwen/settings.json"
if [[ -r "$qs" ]]; then
  cp -p "$qs" "$qs.bak"
  if python3 - "$qs" <<'PY'
import json, sys
p = sys.argv[1]
with open(p) as f:
    d = json.load(f)
d.setdefault("tools", {})["approvalMode"] = "auto"
with open(p, "w") as f:
    json.dump(d, f, indent=2)
    f.write("\n")
PY
  then
    echo "OK   tools.approvalMode = auto in $qs (old copy: $qs.bak)"
  else
    cp -p "$qs.bak" "$qs"
    echo "MISS couldn't edit $qs (not plain JSON?); left as it was. Set \"tools\": {\"approvalMode\": \"auto\"} by hand"
  fi
else
  echo "MISS no $qs; set up Qwen Code first"
fi

echo "== certificate timer (asks for your password)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
sed -e "s/@USER@/$user/" -e "s/@HOST@/$host/" "$src/systemd/qwen-serve-cert.service" >"$tmp/qwen-serve-cert.service"
# shellcheck disable=SC2016 # expanded by the inner bash, from its arguments
pkexec bash -c '
  set -e
  install -d /usr/local/lib/qwen-serve
  install -m 0755 "$1/qwen-serve-cert.sh" /usr/local/lib/qwen-serve/qwen-serve-cert.sh
  install -m 0644 "$2/qwen-serve-cert.service" /etc/systemd/system/qwen-serve-cert.service
  install -m 0644 "$1/systemd/qwen-serve-cert.timer" /etc/systemd/system/qwen-serve-cert.timer
  loginctl enable-linger "$3"
  systemctl daemon-reload
  systemctl enable --now qwen-serve-cert.timer
  systemctl start qwen-serve-cert.service
' _ "$src" "$tmp" "$user"
echo "OK   certificate in /var/lib/qwen-serve-cert, qwen-serve-cert.timer enabled"

echo "== start"
systemctl --user enable qwen-serve.service >/dev/null 2>&1
systemctl --user restart qwen-serve.service
url="https://$host:$port"
code=000
for _ in $(seq 30); do
  code="$(curl -s -o /dev/null -m 5 -w '%{http_code}' "$url/" || true)"
  [[ "$code" == 200 ]] && break
  sleep 2
done

echo "== checks"
[[ "$code" == 200 ]] && echo "OK   page answers at $url ($code)" || echo "MISS page at $url answered $code; see: journalctl --user -u qwen-serve -n 50"
token="$(cat "$conf/token")"
withkey="$(curl -s -o /dev/null -m 10 -w '%{http_code}' -H "Authorization: Bearer $token" "$url/health" || true)"
[[ "$withkey" == 200 ]] && echo "OK   /health with the token ($withkey)" || echo "MISS /health with the token answered $withkey"
nokey="$(curl -s -o /dev/null -m 10 -w '%{http_code}' "$url/workspace/mcp" || true)"
[[ "$nokey" == 401 ]] && echo "OK   refuses calls without the token ($nokey)" || echo "MISS a call without the token answered $nokey (expected 401)"
systemctl list-timers qwen-serve-cert.timer --no-pager | head -2 || true # head closes the pipe early; not a failure

echo "== phone link"
(umask 077 && printf '%s/#token=%s\n' "$url" "$token" >"$conf/phone-link")
echo "Saved in $conf/phone-link (it holds the token; keep it private)."
# Send it to the Fold over KDE Connect (your pick). The phone has to be on the
# home Wi-Fi. Set QWEN_SERVE_PHONE to a device id to pick another phone.
if command -v kdeconnect-cli >/dev/null; then
  phone="${QWEN_SERVE_PHONE:-}"
  if [[ -z "$phone" ]]; then
    phone="$(kdeconnect-cli -a --id-name-only 2>/dev/null | grep -i fold | head -n1 | cut -d' ' -f1 || true)"
  fi
  if [[ -n "$phone" ]] && kdeconnect-cli -d "$phone" --share "$(cat "$conf/phone-link")" >/dev/null 2>&1; then
    echo "OK   sent to the phone over KDE Connect (device $phone). Open it in Chrome on the Fold."
  else
    echo "MISS couldn't send over KDE Connect. Is the Fold on home Wi-Fi? Devices it can reach now:"
    kdeconnect-cli -a 2>/dev/null || true
    echo "     Send it again: bash $src/install.sh   (or: kdeconnect-cli -d <id> --share \"\$(cat $conf/phone-link)\")"
  fi
else
  echo "MISS kdeconnect-cli not found; the link is in $conf/phone-link"
fi

if [[ "$code" == 200 && "$withkey" == 200 ]]; then
  echo "RESULT: installed. Open the phone link on the Fold, then add it to the home screen."
else
  echo "RESULT: installed, but a check failed (see MISS lines)."
fi
