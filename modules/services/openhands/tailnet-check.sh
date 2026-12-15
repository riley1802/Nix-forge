#!/usr/bin/env bash
# Start-up check: the desktop's tailnet address in the options
# (my.services.openhands.wall.desktopTailnetIp) must be the one tailscale really
# has. The wall's doors for SearXNG and Crawl4AI and the containers' --add-host
# entry both use the configured one; if the desktop is given a new address they
# silently point at nothing. A mismatch fails this service (red in "What's
# running", and openhands-tailnet-alert posts to ntfy).
#   EXPECTED_IP     the configured address
#   WAIT_SECONDS    how long tailscale may take to have an address (default 90)
#   RETRY_EVERY     seconds between asks (default 3)
set -uo pipefail
: "${EXPECTED_IP:?EXPECTED_IP: the configured tailnet address}"
wait="${WAIT_SECONDS:-90}" every="${RETRY_EVERY:-3}"
deadline=$((SECONDS + wait))
actual=""
while :; do
  actual="$(tailscale ip -4 2>/dev/null | head -n 1)"
  [[ -n "$actual" ]] && break
  ((SECONDS >= deadline)) && break
  sleep "$every"
done
if [[ -z "$actual" ]]; then
  echo "tailnet-check: tailscale does not answer 'tailscale ip -4' after ${wait}s, so the address $EXPECTED_IP cannot be checked" >&2
  exit 1
fi
if [[ "$actual" != "$EXPECTED_IP" ]]; then
  echo "tailnet-check: this desktop's tailnet address is $actual but the options say $EXPECTED_IP." >&2
  echo "tailnet-check: SearXNG and Crawl4AI do not answer inside the OpenHands containers until my.services.openhands.wall.desktopTailnetIp is $actual." >&2
  exit 1
fi
echo "tailnet-check: the desktop's tailnet address is $actual, as configured"
