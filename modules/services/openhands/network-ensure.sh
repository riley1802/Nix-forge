#!/usr/bin/env bash
# Makes one copy's Podman network match the options, before its container starts.
#   network-ensure.sh <name> <subnet> <gateway> <bridge> [old-network-name...]
# - missing: created.
# - there and the same subnet, gateway and bridge: left alone.
# - there but different (an option changed): removed and made again. If a
#   container is on it, that is an error and nothing is touched: pulling the
#   network from under a running container would cut it off.
# - each old-network-name (the single shared network of an earlier version) is
#   removed when nothing is on it. If a container still is (the night copy keeps
#   running across a deploy), it is left, said so, and the next run removes it.
# Needs podman and jq on the PATH.
set -euo pipefail
name="${1:?network name}" subnet="${2:?subnet}" gateway="${3:?gateway}" bridge="${4:?bridge name}"
shift 4

attached() { podman ps -a --filter "network=$1" --format '{{.Names}}'; }

if podman network exists "$name"; then
  have="$(podman network inspect "$name" | jq -r '.[0] | "\(.subnets[0].subnet) \(.subnets[0].gateway) \(.network_interface)"')"
  if [[ "$have" == "$subnet $gateway $bridge" ]]; then
    echo "network-ensure: $name is as configured ($have)"
  else
    on="$(attached "$name" | paste -sd' ')"
    if [[ -n "$on" ]]; then
      echo "network-ensure: $name is '$have' but the options say '$subnet $gateway $bridge', and $on is on it. Stop it first." >&2
      exit 1
    fi
    echo "network-ensure: $name is '$have', the options say '$subnet $gateway $bridge': making it again"
    podman network rm "$name"
    podman network create --subnet "$subnet" --gateway "$gateway" --interface-name "$bridge" "$name"
  fi
else
  podman network create --subnet "$subnet" --gateway "$gateway" --interface-name "$bridge" "$name"
fi

for old in "$@"; do
  podman network exists "$old" || continue
  on="$(attached "$old" | paste -sd' ')"
  if [[ -n "$on" ]]; then
    echo "network-ensure: the old shared network $old still has $on on it; left for now, removed at the next start"
  else
    echo "network-ensure: removing the old shared network $old"
    podman network rm "$old"
  fi
done
