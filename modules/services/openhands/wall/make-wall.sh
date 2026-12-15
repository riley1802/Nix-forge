#!/usr/bin/env bash
# Fills in wall.nft.in and prints the ruleset.
#   NETS="podman-ohd:10.90.1.1 podman-ohn:10.90.2.1" MINTY_IP=... MINTY_PORT=8090 \
#   DESKTOP_IP=... HOST_PORTS="8888, 11235" BLOCKED="100.64.0.0/10, 10.0.0.0/8, ..." \
#   make-wall.sh wall.nft.in
# NETS is "bridge:gateway" for each copy's network. Each bridge may use ssh and
# DNS on its own gateway address and on no other.
set -euo pipefail
template="${1:?wall.nft.in}"
: "${NETS:?}" "${MINTY_IP:?}" "${MINTY_PORT:?}" "${DESKTOP_IP:?}" "${HOST_PORTS:?}" "${BLOCKED:?}"
bridges="" rules=""
for net in $NETS; do
  bridge="${net%%:*}" gateway="${net#*:}"
  bridges+="${bridges:+, }\"$bridge\""
  for rule in "tcp dport 22" "udp dport 53" "tcp dport 53"; do
    rules+="    iifname \"$bridge\" ip daddr $gateway $rule accept"$'\n'
  done
done
rules="${rules%$'\n'}"
while IFS= read -r line || [[ -n "$line" ]]; do
  if [[ "$line" == "@GATEWAY_RULES@" ]]; then
    printf '%s\n' "$rules"
    continue
  fi
  line="${line//@BRIDGES@/$bridges}"
  line="${line//@MINTY_IP@/$MINTY_IP}"
  line="${line//@MINTY_PORT@/$MINTY_PORT}"
  line="${line//@DESKTOP_IP@/$DESKTOP_IP}"
  line="${line//@HOST_PORTS@/$HOST_PORTS}"
  line="${line//@BLOCKED@/$BLOCKED}"
  printf '%s\n' "$line"
done <"$template"
