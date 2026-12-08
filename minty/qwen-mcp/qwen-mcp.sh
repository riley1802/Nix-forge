#!/usr/bin/env bash
# Starts the Qwen connector (qwen_mcp.py). Run by the user unit qwen-mcp.service.
set -euo pipefail
lib="$HOME/.local/lib/qwen-mcp"
conf="$HOME/.config/qwen-mcp"
set -a
# shellcheck disable=SC1091 # Riley's own settings file
[[ -r "$conf/qwen-mcp.env" ]] && . "$conf/qwen-mcp.env"
set +a
# Qwen Code lives under nvm's default Node, which a systemd unit doesn't load.
export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
# shellcheck disable=SC1091
[[ -s "$NVM_DIR/nvm.sh" ]] && . "$NVM_DIR/nvm.sh" && nvm use --silent default >/dev/null
command -v qwen >/dev/null || echo "qwen-mcp: qwen (Qwen Code) not found; qwen_code will fail, the rest works" >&2
for f in github-client-id github-client-secret jwt-signing-key; do
  [[ -s "$conf/$f" ]] || { echo "qwen-mcp: missing $conf/$f; run save-github-app.sh (or install.sh)" >&2; exit 1; }
done
exec "$lib/venv/bin/python" -I "$lib/qwen_mcp.py"
