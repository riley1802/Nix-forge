#!/usr/bin/env bash
# Saves the GitHub sign-in app's Client ID and Client secret for the Qwen
# connector. Run it first; it waits while you copy each value from GitHub.
#   bash minty/qwen-mcp/save-github-app.sh
set -euo pipefail
conf="$HOME/.config/qwen-mcp"
mkdir -p "$conf"
chmod 700 "$conf"
read -r -p "Paste the Client ID, then press Enter: " id
id="$(printf '%s' "$id" | tr -d '[:space:]')"
[[ "$id" =~ ^[A-Za-z0-9._-]{10,}$ ]] || { echo "RESULT: that doesn't look like a Client ID; nothing saved"; exit 1; }
read -r -s -p "Paste the Client secret (it stays hidden), then press Enter: " secret
echo
secret="$(printf '%s' "$secret" | tr -d '[:space:]')"
[[ ${#secret} -ge 20 ]] || { echo "RESULT: that secret looks too short; nothing saved"; exit 1; }
(umask 077 && printf '%s\n' "$id" >"$conf/github-client-id" && printf '%s\n' "$secret" >"$conf/github-client-secret")
echo "OK   saved in $conf (mode 600)"
if systemctl --user cat qwen-mcp.service >/dev/null 2>&1; then
  systemctl --user restart qwen-mcp.service
  sleep 3
  if systemctl --user is-active --quiet qwen-mcp.service; then
    echo "RESULT: saved, connector restarted"
  else
    echo "RESULT: saved, but the connector didn't start; see: journalctl --user -u qwen-mcp -n 50"
  fi
else
  echo "RESULT: saved. Now run: bash minty/qwen-mcp/install.sh"
fi
