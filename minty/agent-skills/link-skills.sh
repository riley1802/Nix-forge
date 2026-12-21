#!/usr/bin/env bash
# Links Riley's skills from this Nix-forge clone into Qwen Code (~/.qwen/skills),
# opencode (~/.config/opencode/skills) and ~/.claude/skills (read by Claude Code
# and by Cursor; Riley's pick Dec 19 2026) on Minty. Safe to run again: it adds
# or refreshes links, and clears links into this clone whose skill is gone. It
# deletes nothing else. A real folder (not a link) with the same name is left
# alone and reported.
# Usage: bash ~/Nix-forge/minty/agent-skills/link-skills.sh [--check]
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
targets=("$HOME/.qwen/skills" "$HOME/.config/opencode/skills" "$HOME/.claude/skills")
check_only=0
[ "${1:-}" = "--check" ] && check_only=1

# name -> folder in the repo
declare -A src
for d in "$repo"/agent-skills/skills/*/; do
  [ -f "$d/SKILL.md" ] || continue
  src[$(basename "$d")]="${d%/}"
done

fail=0
for t in "${targets[@]}"; do
  [ "$check_only" = 1 ] || mkdir -p "$t"
  # A skill that was moved or removed leaves a dead link behind.
  for link in "$t"/*; do
    [ -L "$link" ] && [ ! -e "$link" ] || continue
    case "$(readlink "$link")" in "$repo"/*) ;; *) continue ;; esac
    if [ "$check_only" = 1 ]; then
      echo "DEAD    $link"
      fail=1
    else
      rm "$link"
      echo "PRUNED  $link"
    fi
  done
  for name in $(printf '%s\n' "${!src[@]}" | sort); do
    want="${src[$name]}"
    link="$t/$name"
    if [ -L "$link" ] && [ "$(readlink "$link")" = "$want" ]; then
      echo "OK      $link"
    elif [ -e "$link" ] && [ ! -L "$link" ]; then
      echo "SKIP    $link is a real folder, not a link; left as it is"
      fail=1
    elif [ "$check_only" = 1 ]; then
      echo "MISSING $link"
      fail=1
    else
      ln -sfn "$want" "$link"
      echo "LINKED  $link -> $want"
    fi
  done
done

if [ "$fail" = 0 ]; then
  echo "RESULT: OK, ${#src[@]} skills linked for Qwen Code, opencode, Claude Code and Cursor"
else
  echo "RESULT: FAIL, see the SKIP, MISSING or DEAD lines above"
  exit 1
fi
