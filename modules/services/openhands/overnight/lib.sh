# shellcheck shell=bash
# Git and GitHub work shared by the night script and the day PR helper.
# The caller sets STATE (private folder), WORK (the agent's folders),
# GITHUB_GIT_BASE and GH_TOKEN, and writes $STATE/run/secrets (one key a line).
#
# The one rule: git is never run inside a folder the agent can write. The
# script keeps its own bare clone of each repo and only fetches from the
# agent's folder into it.

# Changes to these never leave this machine through the agent.
PROTECTED='^(\.github|\.githooks|secrets|tools|flake\.nix|flake\.lock)(/|$)'

GIT_SAFE=(-c core.hooksPath=/dev/null -c core.fsmonitor=false
  -c credential.helper= -c 'credential.helper=!gh auth git-credential')
cgit() { git "${GIT_SAFE[@]}" "$@"; }

folder_name() { echo "${1//\//__}"; }
clean_dir() { echo "$STATE/clones/$(folder_name "$1").git"; }

default_branch() { gh api "repos/$1" | jq -er .default_branch; }

clean_update() { # repo
  local dir url="$GITHUB_GIT_BASE/$1.git"
  dir="$(clean_dir "$1")"
  if [[ ! -d "$dir" ]]; then
    mkdir -p "$STATE/clones"
    cgit clone -q --bare "$url" "$dir" || return 1
  fi
  cgit -C "$dir" fetch -q --prune "$url" '+refs/heads/*:refs/heads/*'
}

remove_tree() { # path the agent may have touched
  if [[ -L "$1" ]]; then
    rm -f -- "$1"
  elif [[ -e "$1" ]]; then
    chmod -R u+rwX -- "$1" 2>/dev/null
    rm -rf -- "$1"
  fi
}

# Replaces the agent's folder for a repo with a new clone on <branch>: made
# from <base>, or, with "existing", the branch as GitHub has it. Built where
# the agent cannot reach it, then moved into place.
fresh_clone() { # repo, branch, base [, existing]
  local repo="$1" branch="$2" from="$3" tmp="$STATE/staging" dest
  dest="$WORK/$(folder_name "$1")"
  [[ "${4:-}" == "existing" ]] && from="$branch"
  clean_update "$repo" || return 1
  remove_tree "$tmp"
  cgit clone -q --no-local "$(clean_dir "$repo")" "$tmp" || return 1
  cgit -C "$tmp" checkout -q -B "$branch" "origin/$from" || return 1
  echo '/.overnight/' >>"$tmp/.git/info/exclude"
  cgit -C "$tmp" config user.name "OpenHands night agent" &&
    cgit -C "$tmp" config user.email "openhands@localhost" &&
    cgit -C "$tmp" remote set-url origin "https://github.com/$repo.git" || return 1
  mkdir -p "$tmp/.overnight"
  remove_tree "$dest"
  mv -T "$tmp" "$dest"
}

# True if a .git folder holds only plain files and folders. A link there would
# have git read a file of ours; a pipe would have it wait for ever.
plain_git_dir() {
  local odd
  odd="$(find "$1" ! -type f ! -type d -print -quit 2>/dev/null)" && [[ -z "$odd" ]]
}

# Fetches the agent's branch into the clean clone, as refs/collected/<branch>.
collect_branch() { # repo, branch [, the agent's folder]
  local from="${3:-$WORK/$(folder_name "$1")}"
  # A link here would have git read some other repository.
  [[ ! -L "$from" && -d "$from/.git" && ! -L "$from/.git" ]] || return 1
  plain_git_dir "$from/.git" || return 1
  # The agent can change its folder while git reads it, so: a time limit, and
  # no error text, which can quote what it was pointed at.
  timeout -k 10 "${FETCH_TIMEOUT:-300}" git "${GIT_SAFE[@]}" -C "$(clean_dir "$1")" \
    -c fetch.fsckObjects=true fetch -q --no-tags --no-recurse-submodules \
    "$from" "+refs/heads/$2:refs/collected/$2" 2>/dev/null
}

new_commits() { # repo, branch, the branch on GitHub to count from
  local n
  n="$(cgit -C "$(clean_dir "$1")" rev-list --count "refs/heads/$3..refs/collected/$2" 2>/dev/null)" || return 1
  ((n > 0))
}

# Prints the protected paths the branch changes. 0 some, 1 none, 2 could not
# compare.
protected_paths_changed() { # repo, base, branch
  local list
  list="$(
    cgit -C "$(clean_dir "$1")" diff --no-renames --no-ext-diff --name-only -z \
      "refs/heads/$2...refs/collected/$3" | tr '\0' '\n'
    exit "${PIPESTATUS[0]}"
  )" || return 2
  grep -E "$PROTECTED" <<<"$list"
}

# True if a commit on the branch holds one of this machine's keys (or if that
# cannot be checked).
secrets_in_commits() { # repo, base, branch
  local text
  text="$(cgit -C "$(clean_dir "$1")" log -p --text --no-ext-diff --no-textconv --diff-merges=first-parent \
    --format='%an %ae %B' "refs/heads/$2..refs/collected/$3" | tr -d '\0')" || return 0
  [[ -r "$STATE/run/secrets" ]] || return 0
  # An absent key leaves an empty line, which as a pattern matches everything.
  grep -qF -f <(sed '/^$/d' "$STATE/run/secrets") <<<"$text"
}

# Removes this machine's keys from text before it goes to GitHub.
redact() {
  local text="$1" secret
  while IFS= read -r secret; do
    [[ -n "$secret" ]] && text="${text//"$secret"/[removed]}"
  done <"$STATE/run/secrets"
  printf '%s' "$text"
}

# Keeps a half-done branch on this machine: the next task replaces the
# agent's folder.
keep_unfinished() { # repo, branch, the branch on GitHub to count from
  collect_branch "$1" "$2" && new_commits "$1" "$2" "$3" &&
    cgit -C "$(clean_dir "$1")" update-ref "refs/unfinished/$2" "refs/collected/$2"
}

# A change the agent may not publish is not dropped: it goes into an issue as
# text, for Riley. Nothing is applied. Prints the issue's URL.
hold_change() { # repo, base, branch, title
  local repo="$1" head="Needs your ok: $4" patch mark fence box found number url
  patch="$(cgit -C "$(clean_dir "$repo")" diff --no-ext-diff --no-textconv \
    "refs/heads/$2...refs/collected/$3" | tr -d '\0')" || return 1
  patch="$(redact "$patch" | LC_ALL=C head -c 50000)"
  mark="<!-- change $(sha256sum <<<"$patch" | cut -c1-16) -->"
  # Longer than any run of ~ inside, so the text cannot close its own box.
  fence="~~~~~~~~~~"
  while [[ "$patch" == *"$fence"* ]]; do fence+="~"; done
  box="$mark
From $3, against $2 (cut off after 50,000 bytes):

${fence}diff
$patch
$fence"
  found="$(gh api "repos/$repo/issues?state=open&per_page=100" |
    jq -c --arg t "$head" 'map(select(.title == $t)) | .[0] // empty')" || return 1
  if [[ -z "$found" ]]; then
    jq -n --arg t "$head" --arg b "The agent changed files it may not publish by itself, so there is no pull request and nothing is applied.

$box" '{title: $t, body: $b}' | gh api -X POST "repos/$repo/issues" --input - | jq -er .html_url
    return
  fi
  number="$(jq -r .number <<<"$found")"
  url="$(jq -r .html_url <<<"$found")"
  if ! jq -e --arg m "$mark" '.body | contains($m)' <<<"$found" >/dev/null; then
    jq -n --arg b "$box" '{body: $b}' |
      gh api -X POST "repos/$repo/issues/$number/comments" --input - >/dev/null || return 1
  fi
  echo "$url"
}

# Pushes the collected branch and opens (or updates) its pull request.
# Prints the PR's URL, or why not. 0 published, 3 refused, 1 failed.
# Never forces, never touches a branch outside <prefix>/, never merges.
publish() { # repo, branch, prefix, base, title, body
  local repo="$1" branch="$2" prefix="$3" base="$4" title body paths rc number url
  title="$(redact "$5")"
  # GitHub refuses a title over 256 characters, "Needs your ok: " included.
  title="${title:0:200}"
  body="$(redact "$6")"
  if [[ "$branch" != "$prefix"/* ]] || ! cgit check-ref-format "refs/heads/$branch"; then
    echo "the branch $branch is not a $prefix/ branch"
    return 3
  fi
  # First, so a key can never end up in the text posted for a held change.
  if secrets_in_commits "$repo" "$base" "$branch"; then
    echo "a commit holds one of this machine's keys"
    return 3
  fi
  paths="$(protected_paths_changed "$repo" "$base" "$branch")"
  rc=$?
  if ((rc == 2)); then
    echo "$branch could not be compared with $base"
    return 3
  elif ((rc == 0)); then
    if url="$(hold_change "$repo" "$base" "$branch" "${title:-$branch}")"; then
      echo "it changes protected paths: $(paste -sd' ' <<<"$paths"). The change is in $url for Riley to ok"
    else
      echo "it changes protected paths: $(paste -sd' ' <<<"$paths"), and it could not be posted for Riley"
    fi
    return 3
  fi
  if ! cgit -C "$(clean_dir "$repo")" push -q "$GITHUB_GIT_BASE/$repo.git" \
    "refs/collected/$branch:refs/heads/$branch" >&2; then
    echo "GitHub refused the push of $branch"
    return 1
  fi
  number="$(gh api "repos/$repo/pulls?state=open&head=${repo%%/*}:$branch" | jq -r '.[0].number // empty')"
  if [[ -z "$number" ]]; then
    url="$(jq -n --arg t "${title:-$branch}" --arg h "$branch" --arg b "$base" --arg d "$body" \
      '{title: $t, head: $h, base: $b, body: $d}' |
      gh api -X POST "repos/$repo/pulls" --input - | jq -er .html_url)" || {
      echo "$branch was pushed, but the pull request could not be opened"
      return 1
    }
  elif [[ -n "$title" ]]; then
    url="$(jq -n --arg t "$title" --arg d "$body" '{title: $t, body: $d}' |
      gh api -X PATCH "repos/$repo/pulls/$number" --input - | jq -r .html_url)"
  else
    url="$(gh api "repos/$repo/pulls/$number" | jq -r .html_url)"
  fi
  echo "$url"
}

# Waits for the checks on a commit. Prints passed, failed, running, none, or
# unknown (GitHub could not be asked).
wait_for_checks() { # repo, sha
  local start runs count state="unknown"
  start="$(date +%s)"
  while :; do
    if runs="$(gh api "repos/$1/actions/runs?head_sha=$2&per_page=100" | jq -ce .workflow_runs)"; then
      count="$(jq length <<<"$runs")"
      if ((count > 0)); then
        if jq -e 'all(.status == "completed")' <<<"$runs" >/dev/null; then
          if jq -e 'any(.conclusion == "failure" or .conclusion == "timed_out")' <<<"$runs" >/dev/null; then
            echo failed
          else
            echo passed
          fi
          return
        fi
        state="running"
      else
        state="none"
        (($(date +%s) - start >= CHECK_APPEAR_SECONDS)) && break
      fi
    fi
    (($(date +%s) - start >= CHECK_MAX_SECONDS || $(date +%s) >= STOP_EPOCH)) && break
    sleep "$CHECK_POLL_SECONDS"
  done
  echo "$state"
}

# Writes the end of the failed jobs' logs (at most 3 jobs, 200 lines each).
failed_logs() { # repo, sha, outfile
  local run job name count=0
  : >"$3"
  while read -r -u 7 run; do
    while read -r -u 8 job name; do
      ((count >= 3)) && return 0
      {
        echo "== job: $name"
        gh api "repos/$1/actions/jobs/$job/logs" | tail -n 200 | cut -c1-400
      } >>"$3"
      count=$((count + 1))
    done 8< <(gh api "repos/$1/actions/runs/$run/jobs" |
      jq -r '.jobs[] | select(.conclusion == "failure" or .conclusion == "timed_out") | "\(.id) \(.name)"')
  done 7< <(gh api "repos/$1/actions/runs?head_sha=$2&per_page=100" |
    jq -r '.workflow_runs[] | select(.conclusion == "failure" or .conclusion == "timed_out") | .id')
}
