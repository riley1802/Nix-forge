#!/usr/bin/env bash
# Root part: gets Tailscale's HTTPS certificate for Minty's tailnet name and
# puts a copy qwen serve can read in /var/lib/qwen-serve-cert. Run daily by
# qwen-serve-cert.timer. Tailscale keeps the certificate cached and renews it
# from Let's Encrypt before it runs out; when the copy changes, this restarts
# the user service so qwen serve loads the new one.
set -euo pipefail

user="${QWEN_SERVE_USER:?QWEN_SERVE_USER is not set}"
host="${QWEN_SERVE_HOST:?QWEN_SERVE_HOST is not set}"
group="$(id -gn "$user")"
dir=/var/lib/qwen-serve-cert

install -d -m 0750 -o root -g "$group" "$dir"
before="$(sha256sum "$dir/$host.crt" 2>/dev/null || true)"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
tailscale cert --cert-file "$tmp/$host.crt" --key-file "$tmp/$host.key" "$host"
install -m 0644 -o root -g "$group" "$tmp/$host.crt" "$dir/$host.crt"
install -m 0640 -o root -g "$group" "$tmp/$host.key" "$dir/$host.key"

after="$(sha256sum "$dir/$host.crt")"
if [[ "$before" != "$after" ]]; then
  echo "qwen-serve-cert: certificate changed; restarting qwen-serve for $user"
  systemctl --user -M "$user@" try-restart qwen-serve.service || true
else
  echo "qwen-serve-cert: certificate unchanged"
fi
openssl x509 -in "$dir/$host.crt" -noout -enddate 2>/dev/null || true
