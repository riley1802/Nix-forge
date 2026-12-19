#!/usr/bin/env bash
# Builds the folder a copy sees at ~/.agents/skills (read-only mount).
#   make-skills.sh <agent-skills dir> <module skills dir> <day-pull-requests.md> <notes dir> <dest> <day|night>
# - the 14 skills of agent-skills/skills, and this module's own (planning).
#   Left out: cassini-feature-add (Riley's pick, Dec 19 2026): it needs him at
#   the computer, pushes, merges and SSH to the desktop, which no copy can do.
# - riley-core.md as a plain file: no front matter means "always loaded", in
#   every conversation (checked against the real image by test-image.sh)
# - the day copy's pull request instructions (also always loaded)
# - that copy's note on what it cannot do from its container, if there is one
# Used by openhands.nix and by test-image.sh, so the test sees what runs.
set -euo pipefail
agent_skills="${1:?agent-skills dir}" own_skills="${2:?module skills dir}" pr_file="${3:?day-pull-requests.md}"
notes="${4:?notes dir}" dest="${5:?dest dir}" copy="${6:?day or night}"
case "$copy" in day | night) ;; *)
  echo "make-skills: the copy is day or night, not '$copy'" >&2
  exit 1
  ;;
esac
mkdir -p "$dest"
left_out=(cassini-feature-add)
for dir in "$agent_skills"/skills/*/; do
  name="$(basename "$dir")"
  [[ " ${left_out[*]} " == *" $name "* ]] && continue
  cp -rL --no-preserve=mode "$dir" "$dest/$name"
done
cp -rL --no-preserve=mode "$own_skills/." "$dest/"
cp -L --no-preserve=mode "$agent_skills/riley-core.md" "$dest/riley-core.md"
if [[ "$copy" == day ]]; then cp -L --no-preserve=mode "$pr_file" "$dest/pull-requests.md"; fi
if [[ -f "$notes/$copy.md" ]]; then cp -L --no-preserve=mode "$notes/$copy.md" "$dest/this-container.md"; fi
chmod -R a+rX "$dest"
