#!/usr/bin/env bash
# Installs (or updates) the What's running page on Minty, the same program the
# desktop runs (modules/monitoring/whats-running). No drift check here: it shows
# what is running, who started it, and what has crashed.
# Run it as yourself, from a Nix-forge clone:
#   bash minty/whats-running/install.sh
# It asks for your password once, through pkexec. Safe to run again.
set -euo pipefail

src="$(cd "$(dirname "$(readlink -f "$0")")/../../modules/monitoring/whats-running" && pwd)"
port=8098
command -v python3 >/dev/null || { echo "RESULT: python3 missing"; exit 1; }
command -v tailscale >/dev/null || { echo "RESULT: tailscale missing"; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cp "$src/whats_running.py" "$src/page.html" "$tmp/"
cat >"$tmp/meta.json" <<'JSON'
{"drift": false, "label": "Minty", "sources": {}, "direct": {}, "nixos": {}, "expected": [], "compose": {}, "spawned": [],
 "others": [{"name": "Desktop", "url": "https://nixos.taile9f484.ts.net:8098/"}]}
JSON

cat >"$tmp/whats-running-collect.service" <<'UNIT'
[Unit]
Description=What's running: reads this computer's services and programs

[Service]
ExecStart=/usr/bin/python3 /usr/local/lib/whats-running/whats_running.py collect --meta /usr/local/lib/whats-running/meta.json --out /run/whats-running/state.json
RuntimeDirectory=whats-running
RuntimeDirectoryMode=0755
Restart=on-failure
RestartSec=5
NoNewPrivileges=true
ProtectSystem=full
ProtectHome=read-only
IPAddressDeny=any

[Install]
WantedBy=multi-user.target
UNIT

cat >"$tmp/whats-running.service" <<UNIT
[Unit]
Description=What's running: the status page
Wants=whats-running-collect.service
After=whats-running-collect.service

[Service]
ExecStart=/usr/bin/python3 /usr/local/lib/whats-running/whats_running.py serve --state /run/whats-running/state.json --port $port
Restart=on-failure
RestartSec=5
DynamicUser=true
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true
PrivateDevices=true
IPAddressAllow=localhost
IPAddressDeny=any

[Install]
WantedBy=multi-user.target
UNIT

cat >"$tmp/root.sh" <<ROOT
set -euo pipefail
install -d -m 0755 /usr/local/lib/whats-running
install -m 0644 "$tmp/whats_running.py" "$tmp/page.html" "$tmp/meta.json" /usr/local/lib/whats-running/
install -m 0644 "$tmp/whats-running.service" "$tmp/whats-running-collect.service" /etc/systemd/system/
systemctl daemon-reload
systemctl enable whats-running-collect.service whats-running.service
systemctl restart whats-running-collect.service whats-running.service
tailscale serve --bg --https=$port http://127.0.0.1:$port
ROOT
pkexec bash "$tmp/root.sh"

sleep 2
if curl -fsS "http://127.0.0.1:$port/state.json" >/dev/null; then
  echo "RESULT: OK. Open https://rileys-minty.taile9f484.ts.net:$port/"
else
  echo "RESULT: installed, but the page has no data yet. Check: journalctl -u whats-running-collect -n 20"
  exit 1
fi
