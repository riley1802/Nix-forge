#!/usr/bin/env bash
# Fills in wall.nft.in and prints the ruleset.
#   BRIDGE=podman-oh GATEWAY=10.90.0.1 MINTY_IP=... MINTY_PORT=8090 DESKTOP_IP=... \
#   HOST_PORTS="8888, 11235" BLOCKED="100.64.0.0/10, 10.0.0.0/8, ..." make-wall.sh wall.nft.in
set -euo pipefail
template="${1:?wall.nft.in}"
: "${BRIDGE:?}" "${GATEWAY:?}" "${MINTY_IP:?}" "${MINTY_PORT:?}" "${DESKTOP_IP:?}" "${HOST_PORTS:?}" "${BLOCKED:?}"
sed -e "s|@BRIDGE@|$BRIDGE|g" -e "s|@GATEWAY@|$GATEWAY|g" -e "s|@MINTY_IP@|$MINTY_IP|g" \
  -e "s|@MINTY_PORT@|$MINTY_PORT|g" -e "s|@DESKTOP_IP@|$DESKTOP_IP|g" \
  -e "s|@HOST_PORTS@|$HOST_PORTS|g" -e "s|@BLOCKED@|$BLOCKED|g" "$template"
