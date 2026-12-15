#!/usr/bin/env bash
# Puts together the folder both images are built from.
#   make-context.sh <image dir> <phone-tools.sh> <dest dir> <desktop user>
# Used by openhands.nix (so the deployed build) and by verify-tools.sh (so the
# test builds the same thing). The Containerfile's #TOOLS# line becomes one
# layer for the apt packages and one per recipe, in tools.list order.
set -euo pipefail
src="${1:?image dir}" phone_tools="${2:?phone-tools.sh}" dest="${3:?dest dir}" user="${4:?desktop user}"
mkdir -p "$dest/recipes"
cp "$src/install-tools.sh" "$src/profile.sh" "$src/gitignore" "$dest/"
sed "s/User rileyt/User $user/" "$src/ssh_config" >"$dest/ssh_config"
cp "$phone_tools" "$dest/phone-tools"

plan="$(bash "$src/install-tools.sh" --plan "$src/tools.list")"
apt_line="$(sed -n 's/^apt: //p' <<<"$plan")"
read -r -a recipes <<<"$(sed -n 's/^recipe: //p' <<<"$plan")"
block="RUN bash /opt/image/install-tools.sh --apt $apt_line"
for name in "${recipes[@]}"; do
  cp "$src/recipes/$name.sh" "$dest/recipes/$name.sh"
  block+=$'\n'"COPY recipes/$name.sh /opt/image/recipes/$name.sh"
  block+=$'\n'"RUN bash /opt/image/recipes/$name.sh"
done
while IFS= read -r line || [[ -n "$line" ]]; do
  if [[ "$line" == "#TOOLS#" ]]; then printf '%s\n' "$block"; else printf '%s\n' "$line"; fi
done <"$src/Containerfile" >"$dest/Containerfile"
chmod -R u+w "$dest"
