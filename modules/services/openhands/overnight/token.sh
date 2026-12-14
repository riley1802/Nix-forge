# shellcheck shell=bash
# What a GitHub token (in GH_TOKEN) may do, found without changing anything:
# each write is sent with nothing to write, so GitHub answers 422 to a token
# that may and 403 (or 404) to one that may not. Used by the night's preflight
# and by openhands-keys.

# The HTTP status of a write with nothing in it.
write_status() { # repo, contents|issues|pulls
  local path="$2" body='{}' out
  if [[ "$2" == contents ]]; then
    # A branch pointing at a commit that cannot exist is never made.
    path=git/refs
    body='{"ref":"refs/heads/overnight/permission-probe","sha":"0000000000000000000000000000000000000000"}'
  fi
  if out="$(printf '%s' "$body" | gh api -X POST "repos/$1/$path" --input - 2>&1)"; then
    echo 200
  elif [[ "$out" =~ HTTP\ ([0-9]{3}) ]]; then
    echo "${BASH_REMATCH[1]}"
  fi
}

# GitHub's own name for the permission behind an API path.
permission_name() {
  case $1 in
    contents) echo Contents ;;
    issues) echo Issues ;;
    pulls) echo "Pull requests" ;;
    actions/runs) echo Actions ;;
  esac
}

# Prints what is wrong with the token for one repo, a line each; nothing when
# it is right. A night token must write; a day token must not be able to.
token_problems() { # repo, night|day
  local area status
  if ! gh api "repos/$1" >/dev/null 2>&1; then
    echo "$1: the token cannot see it"
    return 0
  fi
  for area in contents issues pulls actions/runs; do
    gh api "repos/$1/$area?per_page=1" >/dev/null 2>&1 ||
      echo "$1: cannot read $(permission_name "$area")"
  done
  for area in contents issues pulls; do
    status="$(write_status "$1" "$area")"
    case "$2:$status" in
      night:422 | day:403 | day:404) ;;
      night:403 | night:404) echo "$1: cannot write $(permission_name "$area")" ;;
      day:422 | day:2*) echo "$1: can write $(permission_name "$area"), and must be read only" ;;
      *) echo "$1: could not test $(permission_name "$area") (GitHub answered ${status:-nothing})" ;;
    esac
  done
  return 0
}
