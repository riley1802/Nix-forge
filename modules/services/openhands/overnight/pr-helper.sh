#!/usr/bin/env bash
# The day copy's pull request helper, run by openhands-pr-helper.service when a
# request appears. The day agent can read GitHub but not write to it, so it
# asks here: $PROJECTS/.pr-requests/<name>.md holds the repo folder, the branch,
# the title (one line each) and then the body. The answer goes to
# <name>.result: the pull request's URL, or why it was refused.
#
# Only agent/ branches of Nix-forge and Cassini are pushed, never with force,
# protected paths are refused, and nothing is ever merged.
set -uo pipefail
shopt -u patsub_replacement 2>/dev/null || true

here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

: "${PROJECTS:?}" "${PR_STATE:?}" "${GITHUB_TOKEN_FILE:?}" "${LLM_KEY_FILE:?}"
: "${TASK_REPO:=riley1802/nix-forge}"
: "${CASSINI_REPO:=riley1802/cassini}"
: "${GITHUB_GIT_BASE:=https://github.com}"

STATE="$PR_STATE"
mkdir -p "$STATE/run" "$STATE/clones"
chmod 700 "$STATE/run"

log() { echo "$*" >&2; }
safe() { python3 -B "$here/saferead.py" "$@"; }
read_key() { tr -d '\r\n' 2>/dev/null <"$1"; }

# The clones belong to Riley or to the agent, not to this user. git is only
# ever pointed at them to fetch, which runs nothing from their settings.
export GIT_CONFIG_GLOBAL="$STATE/gitconfig"
printf '[safe]\n\tdirectory = *\n' >"$GIT_CONFIG_GLOBAL"
export HOME="$STATE"

read_token="${GH_TOKEN:-}"
GH_TOKEN="$(read_key "$GITHUB_TOKEN_FILE")" || true
export GH_TOKEN
trap 'rm -f "$STATE/run/secrets"' EXIT
(
  umask 077
  printf '%s\n' "$GH_TOKEN" "$(read_key "$LLM_KEY_FILE")" "$read_token" \
    "${LOCAL_BACKEND_API_KEY:-}" "${OH_SECRET_KEY:-}" >"$STATE/run/secrets"
)

# Prints the pull request's URL, or "Refused: why" / "Failed: why".
handle() { # request text
  local folder branch title body repo base out
  if [[ -z "$GH_TOKEN" ]]; then
    echo "Failed: this computer has no GitHub write token yet; Riley runs: pkexec openhands-keys"
    return
  fi
  folder="$(sed -n '1{s/[[:space:]]*$//;p;}' <<<"$1")"
  branch="$(sed -n '2{s/[[:space:]]*$//;p;}' <<<"$1")"
  title="$(sed -n '3{s/^#*[[:space:]]*//;p;}' <<<"$1")"
  body="$(tail -n +4 <<<"$1" | sed '/./,$!d')"
  case "${folder,,}" in
    nix-forge) repo="$TASK_REPO" ;;
    cassini) repo="$CASSINI_REPO" ;;
    *)
      echo "Refused: the first line must be Nix-forge or Cassini, not '$folder'."
      return
      ;;
  esac
  if [[ ! "$branch" =~ ^agent/[A-Za-z0-9._/-]+$ ]] || ! cgit check-ref-format "refs/heads/$branch"; then
    echo "Refused: the branch must start with agent/, not '$branch'."
    return
  fi
  [[ -n "$title" ]] || { echo "Refused: the third line must be a title."; return; }
  if [[ -L "$PROJECTS/$folder" || ! -d "$PROJECTS/$folder" ]]; then
    echo "Refused: there is no folder '$folder' in your projects."
    return
  fi
  clean_update "$repo" >&2 || { echo "Failed: GitHub could not be reached."; return; }
  collect_branch "$repo" "$branch" "$PROJECTS/$folder" >&2 ||
    { echo "Refused: $folder has no branch $branch to read."; return; }
  base="$(default_branch "$repo")" || { echo "Failed: GitHub could not be asked."; return; }
  new_commits "$repo" "$branch" "$base" ||
    { echo "Refused: $branch has no commits that $base lacks."; return; }
  if out="$(publish "$repo" "$branch" agent "$base" "$title" "$body")"; then
    echo "$out"
  else
    echo "Refused: $out."
  fi
}

# A link in place of the request folder would lead somewhere else: drop it.
[[ -L "$PROJECTS/.pr-requests" ]] && rm -f -- "$PROJECTS/.pr-requests"

# The agent owns this folder and can lock it; a request that cannot be removed
# would be handled again and again.
[[ -d "$PROJECTS/.pr-requests" ]] && chmod u+rwx -- "$PROJECTS/.pr-requests" 2>/dev/null

# The request file may still be being written.
sleep "${SETTLE_SECONDS:-3}"

while IFS= read -r -u 5 file; do
  [[ "$file" == *.md ]] || continue
  text="$(safe read "$PROJECTS" ".pr-requests/$file")" || text=""
  # Removed first, so a request can never be handled twice.
  safe remove "$PROJECTS" ".pr-requests/$file" ||
    { log "$file: could not remove it, so it was not handled"; continue; }
  answer="$(handle "$text")"
  log "$file: $answer"
  printf '%s\n' "$answer" | safe write "$PROJECTS" ".pr-requests/${file%.md}.result" ||
    log "$file: could not write the answer"
done 5< <(safe list "$PROJECTS" .pr-requests 2>/dev/null)

# A link, folder or pipe posing as a request is not listed above; rename it so
# it cannot keep starting this service.
for file in "$PROJECTS"/.pr-requests/*.md; do
  [[ -L "$file" || (-e "$file" && ! -f "$file") ]] &&
    mv -Tf -- "$file" "$file.ignored.$$"
done
exit 0
