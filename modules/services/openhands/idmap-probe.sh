#!/usr/bin/env bash
# Tries, with a throwaway container, the idmapped-mount option that openhands.nix
# gives the OpenHands folders, and the old form without "@" as a control. It uses
# an explicit uid map from the same high range --userns=auto uses, so it works
# BEFORE the branch is deployed. Changes nothing that stays: a temporary folder
# and container. Needs root (rootful Podman), so:
#   cd ~/nf-pr114 && git pull && pkexec env "PATH=$PATH" bash "$PWD/modules/services/openhands/idmap-probe.sh"
# The whole output is also saved to /var/tmp/idmap-probe.log (readable by all).
# Reads the image the running copies already use, so nothing is downloaded.
set -uo pipefail
log=/var/tmp/idmap-probe.log
exec > >(tee "$log") 2>&1
chmod 644 "$log" 2>/dev/null || true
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
echo "kernel: $(uname -r)   podman: $("$run" --version)"
echo "folder owner on disk: $owner ($ouid:$ogid); the agent in the container is $agent"
map=(--uidmap 0:2147483647:65536 --gidmap 0:2147483647:65536)
echo "container user namespace for the test: ${map[*]}"

# try <label> <idmap option> <user> -> 0 if the user inside sees its folder as
# its own and a file it writes lands on disk owned by the folder's owner.
try() {
  local out seen
  out="$("$run" run --rm "${map[@]}" --user "$3" --entrypoint sh \
    -v "$dir:/d:$2" "$image" -c 'echo "inside: i am $(id -u):$(id -g)"; stat -c "inside: seed owned by %u:%g" /d/seed; touch /d/written 2>&1 && echo "inside: wrote /d/written"' 2>&1)"
  echo "--- $1  (user $3, idmap option: $2)"
  echo "$out"
  seen="$(sed -n 's/^inside: seed owned by //p' <<<"$out")"
  if [[ -e "$dir/written" ]]; then
    echo "on disk: written is owned by $(stat -c '%u:%g' "$dir/written")  (wanted $ouid:$ogid)"
    [[ "$seen" == "$agent:$agent" && "$(stat -c '%u:%g' "$dir/written")" == "$ouid:$ogid" ]] && { rm -f "$dir/written"; return 0; }
  fi
  rm -f "$dir/written"
  return 1
}

# The option exactly as openhands.nix writes it (idmapTo).
module="idmap=uids=@$ouid-$agent-1;gids=@$ogid-$agent-1"
if try "MODULE: @disk-container" "$module" "$agent"; then m=ok; else m=no; fi
# Controls: the two forms without @ that failed on Dec 14 2026 (expected: no).
try "control, no @: container-disk" "idmap=uids=$agent-$ouid-1;gids=$agent-$ogid-1" "$agent" >/dev/null && c1=ok || c1=no
try "control, no @: disk-container" "idmap=uids=$ouid-$agent-1;gids=$ogid-$agent-1" "$agent" >/dev/null && c2=ok || c2=no

echo
echo "--- what root inside does in the same folder (module's option):"
"$run" run --rm "${map[@]}" --user 0 --entrypoint sh -v "$dir:/d:$module" "$image" \
  -c 'touch /d/by-root 2>&1; ls -ln /d' 2>&1 | head -5
[[ -e "$dir/by-root" ]] && echo "on disk: by-root is owned by $(stat -c '%u:%g' "$dir/by-root")"

echo
echo "RESULT: module's option = $m   (controls without @: $c1 / $c2)"
if [[ "$m" == ok ]]; then
  echo "idmap-probe: the mounts work the way openhands.nix writes them."
  exit 0
fi
echo "idmap-probe: the option in openhands.nix does NOT work. Log: $log (send it to Claude)."
exit 1
