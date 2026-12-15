#!/usr/bin/env bash
# Builds the OpenHands image from image/tools.list (the same way the deploy does)
# and runs every tool's check inside it, as the agent's user, in a plain shell and
# in a login shell. Prints each version and the image's size. Changes nothing.
#   bash modules/services/openhands/image/verify-tools.sh                 build, then check
#   bash modules/services/openhands/image/verify-tools.sh --image NAME    check an existing image
# CONTAINER=podman (default) or docker. Rootless is fine. About 10 minutes the first time.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../../../.." && pwd)"
run="${CONTAINER:-podman}"
user="${DESKTOP_USER:-rileyt}"

image=""
if [[ "${1:-}" == "--image" ]]; then
  image="${2:?image name}"
else
  base_line="$(sed -nE 's/^ *image = "(ghcr[^"]+)";$/\1/p' "$here/../openhands.nix")"
  [[ -n "$base_line" ]] || { echo "verify-tools: no image line in openhands.nix" >&2; exit 1; }
  base="$(sed -E 's/:[^:/@]+@/@/' <<<"$base_line")"
  ctx="$(mktemp -d)"
  trap 'rm -rf "$ctx"' EXIT
  bash "$here/make-context.sh" "$here" "$repo/minty/overnight-agent/phone-tools.sh" "$ctx" "$user"
  image="localhost/openhands-verify:latest"
  "$run" build --network=host --build-arg "BASE=$base" -t "$image" -f "$ctx/Containerfile" "$ctx"
fi

failed=0
echo "== image $image"
"$run" image inspect "$image" --format 'size: {{.Size}} bytes'
while IFS= read -r line; do
  line="${line#"${line%%[![:space:]]*}"}"
  [[ -z "$line" || "$line" == \#* ]] && continue
  name="$(awk '{print $2}' <<<"$line")"
  check="${line#*=>}"
  check="${check#"${check%%[![:space:]]*}"}"
  for shell in "sh -c" "bash -lc"; do
    if out="$("$run" run --rm --entrypoint ${shell%% *} "$image" ${shell#* } "$check" 2>&1)"; then
      printf 'ok   %-24s [%s] %s\n' "$name" "${shell%% *}" "$(grep -m1 . <<<"$out")"
    else
      printf 'FAIL %-24s [%s] %s\n' "$name" "${shell%% *}" "$(head -n 3 <<<"$out")"
      failed=1
    fi
  done
done <"$here/tools.list"
# The planning skill's PLAN.md is never committed, in any repo made in the container.
status="$("$run" run --rm --entrypoint sh "$image" -c 'cd "$(mktemp -d)" && git init -q . && touch PLAN.md other.txt && git status --porcelain' 2>&1)"
if [[ "$status" == "?? other.txt" ]]; then
  echo "ok   PLAN.md is ignored by git (other files are not)"
else
  echo "FAIL PLAN.md is not ignored by git: $status"
  failed=1
fi
((failed)) && { echo "verify-tools: some tools did not run" >&2; exit 1; }
echo "verify-tools: every tool runs"
