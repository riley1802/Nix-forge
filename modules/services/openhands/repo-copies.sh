#!/usr/bin/env bash
# Keeps read-only copies of Riley's repos on this desktop, for both OpenHands
# copies to read (mounted read-only at /repos). A task that changes a repo still
# clones its own working copy. Run every 10 minutes by openhands-repo-copies.timer.
#   REPOS_DIR       where the copies go (each as <name>, e.g. Nix-forge)
#   REPO_LIST       "owner/Name owner/Name"
#   GITHUB_GIT_BASE https://github.com (a test points it at local repos)
#   GH_TOKEN        read-only token; given to git through its credential helper
#                   and never written to disk
# A repo that fails keeps its last good copy; the others still update; the exit
# status is 1 if any failed.
set -uo pipefail
: "${REPOS_DIR:?}" "${REPO_LIST:?}"
: "${GITHUB_GIT_BASE:=https://github.com}"
export GIT_TERMINAL_PROMPT=0 # never wait for a person: a bad token fails at once

mkdir -p "$REPOS_DIR"
failed=()

# The token comes from the environment of this one process, not from a file.
git_authed() {
  git -c "credential.helper=!f() { echo username=x-access-token; echo \"password=\${GH_TOKEN:-}\"; }; f" \
    -c core.hooksPath=/dev/null "$@"
}

for repo in $REPO_LIST; do
  name="${repo##*/}"
  dir="$REPOS_DIR/$name"
  url="$GITHUB_GIT_BASE/$repo.git"
  if [[ ! -d "$dir/.git" ]]; then
    rm -rf "$dir.new"
    if git_authed clone -q "$url" "$dir.new" 2>&1; then
      rm -rf "$dir"
      mv "$dir.new" "$dir"
    else
      rm -rf "$dir.new"
      echo "repo-copies: could not clone $repo" >&2
      failed+=("$name")
      continue
    fi
  else
    if ! git_authed -C "$dir" fetch -q --prune origin 2>&1; then
      echo "repo-copies: could not update $repo" >&2
      failed+=("$name")
      continue
    fi
    git -C "$dir" remote set-head origin --auto >/dev/null 2>&1 || true
    branch="$(git -C "$dir" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null)" || branch=""
    branch="${branch#origin/}"
    if [[ -z "$branch" ]]; then
      echo "repo-copies: $repo has no default branch" >&2
      failed+=("$name")
      continue
    fi
    git -C "$dir" checkout -q -f -B "$branch" "origin/$branch"
    git -C "$dir" clean -q -fdx
  fi
  # Anyone may read it: the containers' users are not this one.
  chmod -R a+rX "$dir"
done
chmod a+rx "$REPOS_DIR"

if ((${#failed[@]})); then
  echo "repo-copies: failed: ${failed[*]}" >&2
  exit 1
fi
