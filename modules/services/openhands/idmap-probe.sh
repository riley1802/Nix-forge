#!/usr/bin/env bash
# Settles, with a throwaway container, which way round the idmapped mounts in
# openhands.nix must be written. It uses an explicit uid map (the same thing
# --userns=auto does, from the same high range), so it works BEFORE the branch
# is deployed. Changes nothing that stays: a temporary folder and container.
# Needs root (rootful Podman), so:
#   pkexec env "PATH=$PATH" bash "$PWD/modules/services/openhands/idmap-probe.sh"
# Reads the image the running copies already use, so nothing is downloaded.
set -uo pipefail
run="${CONTAINER:-podman}"
owner="${OWNER_USER:-rileyt}"
ouid="$(id -u "$owner")" ogid="$(id -g "$owner")"
agent=10001

image="${1:-$("$run" ps -a --format '{{.Image}}' --filter name=openhands-day | head -n 1)}"
[[ -n "$image" ]] || { echo "idmap-probe: no OpenHands image found; pass one as the first argument" >&2; exit 2; }
dir="$(mktemp -d /var/tmp/idmap-probe.XXXXXX)"
trap 'rm -rf "$dir"' EXIT
chown "$ouid:$ogid" "$dir"
echo seed >"$dir/seed"
chown "$ouid:$ogid" "$dir/seed"
chmod 0755 "$dir"

echo "image: $image"
echo "folder owner on disk: $owner ($ouid:$ogid); the agent in the container is $agent"
echo "--- /etc/subuid and /etc/subgid get a 'containers' range from this branch (--userns=auto needs it):"
grep -E '^containers:' /etc/subuid /etc/subgid || echo "not there yet (normal before the deploy)"
map=(--uidmap 0:2147483647:65536 --gidmap 0:2147483647:65536)

try() { # label, idmap option
  local out
  out="$("$run" run --rm "${map[@]}" --user "$agent" --entrypoint sh \
    -v "$dir:/d:$2" "$image" -c 'echo "inside: i am $(id -u):$(id -g)"; stat -c "inside: seed owned by %u:%g" /d/seed; touch /d/written 2>&1 && echo "inside: wrote /d/written"' 2>&1)"
  echo "--- $1  (idmap option: $2)"
  echo "$out"
  if [[ -e "$dir/written" ]]; then
    echo "on disk: written is owned by $(stat -c '%u:%g' "$dir/written")  (wanted $ouid:$ogid)"
    [[ "$(stat -c '%u:%g' "$dir/written")" == "$ouid:$ogid" ]] && return 0
  fi
  return 1
}

rm -f "$dir/written"
if try "A: container-user - disk-owner" "idmap=uids=$agent-$ouid-1;gids=$agent-$ogid-1"; then a=ok; else a=no; fi
rm -f "$dir/written"
if try "B: disk-owner - container-user" "idmap=uids=$ouid-$agent-1;gids=$ogid-$agent-1"; then b=ok; else b=no; fi

echo
echo "--- what root inside does in the same folder (idmap A):"
rm -f "$dir/written"
"$run" run --rm "${map[@]}" --user 0 --entrypoint sh \
  -v "$dir:/d:idmap=uids=$agent-$ouid-1;gids=$agent-$ogid-1" "$image" -c 'touch /d/by-root 2>&1; ls -ln /d' 2>&1 | head -5
[[ -e "$dir/by-root" ]] && echo "on disk: by-root is owned by $(stat -c '%u:%g' "$dir/by-root")"

echo
echo "RESULT: A (the order openhands.nix uses) = $a, B (the other way round) = $b"
if [[ "$a" == ok ]]; then echo "idmap-probe: openhands.nix has the right order."; exit 0; fi
if [[ "$b" == ok ]]; then echo "idmap-probe: the order in openhands.nix (idmapTo) must be swapped."; exit 1; fi
echo "idmap-probe: neither worked; send this whole output to Claude."; exit 1
