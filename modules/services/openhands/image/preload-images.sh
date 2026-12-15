#!/usr/bin/env bash
# Builds both copies' images in root's Podman, with the exact names the deploy
# looks for, so the deploy finds them and does not wait about 8 minutes for a
# build (Comin gives a deploy 10). Run it once before merging a change to
# image/, as root:
#   pkexec env "PATH=$PATH" bash "$PWD/modules/services/openhands/image/preload-images.sh"
# Safe to repeat: an image that exists is left alone.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../../../.." && pwd)"
run="${CONTAINER:-podman}"
config="path:$repo#nixosConfigurations.nixos.config"

base_line="$(sed -nE 's/^ *image = "(ghcr[^"]+)";$/\1/p' "$here/../openhands.nix")"
base="$(sed -E 's/:[^:/@]+@/@/' <<<"$base_line")"
ctx="$(nix build --no-link --print-out-paths "$config.system.build.openhandsImageContext")"
for copy in day night; do
  tag="$(nix eval --raw "$config.virtualisation.oci-containers.containers.openhands-$copy.image")"
  if "$run" image exists "$tag"; then
    echo "preload-images: $tag is already built"
  else
    echo "preload-images: building $tag"
    "$run" build --network=host --build-arg "BASE=$base" -t "$tag" -f "$ctx/Containerfile" "$ctx"
  fi
done
"$run" images --format '{{.Repository}}:{{.Tag}}  {{.Size}}' | grep openhands- || true
echo "preload-images: done"
