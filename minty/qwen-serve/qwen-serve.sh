#!/usr/bin/env bash
# Runs Qwen Code's daemon (qwen serve) for the phone. Started by the user unit
# qwen-serve.service. It listens on Minty's Tailscale address only, over HTTPS
# with Tailscale's certificate, and every API call needs the token.
set -euo pipefail

conf="$HOME/.config/qwen-serve"
certdir=/var/lib/qwen-serve-cert
# shellcheck disable=SC1091 # Riley's own settings file
[[ -r "$conf/qwen-serve.env" ]] && . "$conf/qwen-serve.env"
: "${QWEN_SERVE_HOST:=rileys-minty.taile9f484.ts.net}"
: "${QWEN_SERVE_PORT:=4170}"
: "${QWEN_SERVE_WORKSPACE:=$HOME}"

fail() { echo "qwen-serve: $*" >&2; exit 1; }

# Qwen Code lives under nvm's default Node, which a systemd unit doesn't load.
export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
# shellcheck disable=SC1091
[[ -s "$NVM_DIR/nvm.sh" ]] && . "$NVM_DIR/nvm.sh" && nvm use --silent default >/dev/null
command -v qwen >/dev/null || fail "qwen (Qwen Code) not found; is nvm's default Node set?"

[[ -s "$conf/token" ]] || fail "no token at $conf/token; run install.sh again"
QWEN_SERVER_TOKEN="$(tr -d '\n\r' <"$conf/token")"
export QWEN_SERVER_TOKEN

# The PolyStrata key, for settings that name it with envKey.
if [[ -z "${POLYSTRATA_API_KEY:-}" && -r "$HOME/.config/polystrata/api-key" ]]; then
  POLYSTRATA_API_KEY="$(tr -d '\n\r' <"$HOME/.config/polystrata/api-key")"
  export POLYSTRATA_API_KEY
fi

crt="$certdir/$QWEN_SERVE_HOST.crt"
key="$certdir/$QWEN_SERVE_HOST.key"
[[ -r "$crt" && -r "$key" ]] || fail "no readable certificate in $certdir; run: pkexec systemctl start qwen-serve-cert.service"

# Wait for Tailscale to hand out the address (after boot or a resume).
ip=""
for _ in $(seq 60); do
  ip="$(tailscale ip -4 2>/dev/null | head -n1 || true)"
  [[ -n "$ip" ]] && break
  sleep 2
done
[[ -n "$ip" ]] || fail "Tailscale has no IPv4 address yet; is tailscaled up?"

echo "qwen-serve: https://$QWEN_SERVE_HOST:$QWEN_SERVE_PORT on $ip, workspace $QWEN_SERVE_WORKSPACE, qwen $(qwen --version 2>/dev/null)"

# --hostname on the Tailscale address: not loopback, so the daemon needs the
#   token, and Tailscale is the only way in.
# --allow-origin: the page's own address, for its terminal and voice parts
#   (WebSockets), which have their own origin check.
# --session-idle-timeout-ms 0: keep a chat open while the phone is away
#   (the default drops it after 30 minutes).
# --chat-recording: chats are saved, so they can be opened again after a restart.
# --no-token-qr: keep the token out of the journal.
exec qwen serve \
  --hostname "$ip" \
  --port "$QWEN_SERVE_PORT" \
  --workspace "$QWEN_SERVE_WORKSPACE" \
  --tls-cert "$crt" \
  --tls-key "$key" \
  --allow-origin "https://$QWEN_SERVE_HOST:$QWEN_SERVE_PORT" \
  --session-idle-timeout-ms 0 \
  --chat-recording \
  --no-token-qr
