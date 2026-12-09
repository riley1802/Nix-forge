#!/usr/bin/env bash
# Overnight agent, user part. One night's work on Minty:
#   1. wait until Minty has been idle 30 minutes (or the timer woke it),
#   2. act on Riley's feedback on its own open pull requests,
#   3. work through open GitHub issues labeled "overnight" in Nix-forge and
#      Cassini, oldest first,
#   4. then Cassini's build plan with the time left,
#   5. then, with any time still left, hunt: run each repo's checks and tests
#      and file an issue labeled "overnight-found" for each new problem,
# each task in Qwen Code with Qwen4 256K, at most 2 hours, never past 8 AM.
# Issues the agent files itself (label "overnight-found") wait until Riley
# adds the "overnight" label; then a later night works on them.
# After each task Qwen3.6 writes a short report, posted as a comment on the
# task's pull request (or its issue if there is no PR). ntfy only on failure.
#
# Settings: ~/.config/overnight-agent/agent.env (see agent.env.example).
# Logs: ~/overnight/logs/<date>/
# Usage:
#   overnight-agent.sh            normal run (what the timer does)
#   overnight-agent.sh --check    preflight and list tonight's tasks, run nothing
#   OVERNIGHT_SKIP_IDLE=1 overnight-agent.sh   skip the idle wait (testing)
set -uo pipefail
# Issue text may hold "&"; keep it literal in ${var//pattern/text}.
shopt -u patsub_replacement 2>/dev/null || true

here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
conf="${OVERNIGHT_CONF:-$HOME/.config/overnight-agent/agent.env}"
# shellcheck source=/dev/null
[[ -r "$conf" ]] && . "$conf"

: "${TASK_REPO:=riley1802/nix-forge}"
: "${TASK_LABEL:=overnight}"
: "${FOUND_LABEL:=overnight-found}"
: "${CASSINI_REPO:=riley1802/cassini}"
: "${STOP_AT:=08:00}"
: "${IDLE_MINUTES:=30}"
: "${TASK_MAX_SECONDS:=7200}"
: "${RESULT_GRACE_SECONDS:=180}"
: "${CODE_MODEL:=qwen4-35b-a3b-ista-iq3xxs-q8t-256k}"
: "${REPORT_MODEL:=qwen3.6-35b-a3b-ud-q3_k_m}"
: "${POLYSTRATA_URL:=http://127.0.0.1:8090}"
: "${POLYSTRATA_KEY_FILE:=$HOME/.config/polystrata/api-key}"
: "${NTFY_URL:=https://nixos.taile9f484.ts.net:2586}"
: "${NTFY_TOPIC:=overnight}"
: "${NTFY_TOKEN_FILE:=$HOME/.config/overnight-agent/ntfy-token}"
: "${QWEN_HOME_DIR:=$HOME/.config/overnight-agent/qwen-home}"
: "${PROMPTS_DIR:=$here/prompts}"
: "${SKILL_FILE:=$here/SKILL.md}"
: "${WORK_DIR:=$HOME/overnight/work}"
: "${LOG_ROOT:=$HOME/overnight/logs}"

mode="run"
[[ "${1:-}" == "--check" ]] && mode="check"

day="$(date +%F)"
logdir="$LOG_ROOT/$day"
mkdir -p "$logdir" "$WORK_DIR"
exec > >(tee -a "$logdir/run.log") 2>&1

log() { echo "$(date +%T) $*"; }
now() { date +%s; }

stop_epoch="$(date -d "today $STOP_AT" +%s)"
if (($(now) >= stop_epoch)); then
  # Started by hand after 8 AM: give it until 8 AM tomorrow.
  stop_epoch="$(date -d "tomorrow $STOP_AT" +%s)"
fi
left() { echo $((stop_epoch - $(now))); }

runtime="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
woke_flag="$runtime/overnight-agent.woke"

# One run at a time.
exec 9>"$HOME/overnight/.lock"
if ! flock -n 9; then
  log "another run is going; stopping"
  exit 0
fi

ntfy() { # title, message
  local token
  token="$(cat "$NTFY_TOKEN_FILE" 2>/dev/null)" || {
    log "ntfy: no token file at $NTFY_TOKEN_FILE"
    return 0
  }
  curl -fsS -m 30 -H "Authorization: Bearer $token" -H "Title: $1" \
    -d "$2" "$NTFY_URL/$NTFY_TOPIC" >/dev/null ||
    log "ntfy: could not post"
}

fail() { # message: report a whole-run failure and stop
  log "FAILED: $1"
  ntfy "Overnight agent failed" "$1 (log: $logdir/run.log)"
  exit 1
}

# ---------- preflight ----------
# phone-tools (Android tests on the desktop) lives in ~/.local/bin.
export PATH="$HOME/.local/bin:$PATH"
export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
# shellcheck source=/dev/null
[[ -s "$NVM_DIR/nvm.sh" ]] && . "$NVM_DIR/nvm.sh" && nvm use --silent default >/dev/null
command -v qwen >/dev/null || fail "qwen (Qwen Code) not found; is nvm's default Node set?"
command -v gh >/dev/null || fail "gh not found"
command -v jq >/dev/null || fail "jq not found"
gh auth status >/dev/null 2>&1 || fail "gh is not signed in (run: gh auth status)"
POLYSTRATA_API_KEY="$(cat "$POLYSTRATA_KEY_FILE" 2>/dev/null)" ||
  fail "no PolyStrata key at $POLYSTRATA_KEY_FILE"
export POLYSTRATA_API_KEY
curl -fsS -m 20 "$POLYSTRATA_URL/health" >/dev/null || fail "PolyStrata does not answer at $POLYSTRATA_URL"
[[ -r "$QWEN_HOME_DIR/settings.json" ]] || fail "no Qwen Code settings at $QWEN_HOME_DIR"
[[ -r "$SKILL_FILE" ]] || fail "no overnight-agent skill at $SKILL_FILE (run install.sh again)"
log "preflight ok: qwen $(qwen --version 2>/dev/null), stop at $(date -d "@$stop_epoch" '+%F %R')"

# ---------- tasks ----------
list_issues() { # oldest first, both repos: repo<TAB>number<TAB>title
  local r
  for r in "$TASK_REPO" "$CASSINI_REPO"; do
    gh issue list -R "$r" --label "$TASK_LABEL" --state open --limit 100 \
      --json number,title,createdAt | jq -c --arg r "$r" '.[] + {repo: $r}'
  done | jq -rs 'sort_by(.createdAt)[] | "\(.repo)\t\(.number)\t\(.title)"'
}

if [[ "$mode" == "check" ]]; then
  log "tonight's issues labeled $TASK_LABEL in $TASK_REPO and $CASSINI_REPO, oldest first:"
  list_issues | awk -F'\t' '{print "  " $1 "#" $2 "\t" $3}'
  log "then Cassini's plan in $CASSINI_REPO with the time left"
  log "then, with any time still left, a hunt for problems in both repos"
  exit 0
fi

# ---------- labels ----------
# Both repos need both labels: "overnight" (Riley's OK, the agent works on it)
# and "overnight-found" (filed by the agent, waiting for Riley's OK).
ensure_label() { # repo, name, color, description
  local have
  have="$(gh label list -R "$1" --search "$2" --limit 100 --json name -q '.[].name' 2>/dev/null)"
  grep -qx -- "$2" <<<"$have" && return 0
  gh label create "$2" -R "$1" --color "$3" --description "$4" >/dev/null 2>&1 &&
    log "made the label $2 in $1" || log "could not make the label $2 in $1"
}
for r in "$TASK_REPO" "$CASSINI_REPO"; do
  ensure_label "$r" "$TASK_LABEL" 1d76db "The overnight agent works on this (Riley's OK)"
  ensure_label "$r" "$FOUND_LABEL" 5319e7 "Filed by the overnight agent; add the overnight label to have it worked on"
done

# ---------- idle wait ----------
game_running() { pgrep -f '/steamapps/common/' >/dev/null; }
idle_ms() { # prints X idle time, or nothing if no display can be read
  DISPLAY="${DISPLAY:-:0}" XAUTHORITY="${XAUTHORITY:-$HOME/.Xauthority}" \
    xprintidle 2>/dev/null
}
is_idle() {
  game_running && return 1
  local ms
  ms="$(idle_ms)"
  # No readable display (logged out, or the screen is not X) counts as idle.
  [[ -z "$ms" ]] && return 0
  ((ms >= IDLE_MINUTES * 60000))
}

if [[ -n "${OVERNIGHT_SKIP_IDLE:-}" ]]; then
  log "idle wait skipped (OVERNIGHT_SKIP_IDLE)"
elif [[ -e "$woke_flag" ]]; then
  log "the timer woke Minty from sleep: counts as idle"
else
  log "waiting for $IDLE_MINUTES idle minutes (no Steam game running)"
  until is_idle; do
    if (($(left) <= 0)); then
      log "Minty was never idle before $STOP_AT; no run tonight"
      exit 0
    fi
    sleep 60
  done
  log "idle; starting"
fi

# ---------- one task ----------
fill() { # template file, then NAME=value pairs: prints the template filled in
  local text
  text="$(cat "$1")"
  shift
  local kv
  for kv in "$@"; do
    text="${text//\{\{${kv%%=*}\}\}/${kv#*=}}"
  done
  printf '%s\n' "$text"
}

prepare_repo() { # repo, branch[, "existing"] -> sets repo_dir, base
  local repo="$1" branch="$2" from
  repo_dir="$WORK_DIR/${repo//\//__}"
  if [[ ! -d "$repo_dir/.git" ]]; then
    gh repo clone "$repo" "$repo_dir" -- -q || return 1
  fi
  base="$(gh repo view "$repo" --json defaultBranchRef -q .defaultBranchRef.name)" || return 1
  git -C "$repo_dir" fetch -q --prune origin || return 1
  from="origin/$base"
  [[ "${3:-}" == "existing" ]] && from="origin/$branch"
  git -C "$repo_dir" reset -q --hard &&
    git -C "$repo_dir" clean -qfd &&
    git -C "$repo_dir" checkout -q -B "$branch" "$from" || return 1
  grep -qx '/.overnight/' "$repo_dir/.git/info/exclude" 2>/dev/null ||
    echo '/.overnight/' >>"$repo_dir/.git/info/exclude"
  rm -rf "$repo_dir/.overnight"
  mkdir -p "$repo_dir/.overnight"
}

# Runs Qwen Code on one task, then posts the report.
# Args: name (for logs), repo, branch, prompt text, the task's issue as
# owner/name#number or "", for feedback runs the PR's URL (else ""), and
# "nopr" for a hunt (no pull request, no report comment: the issues it
# files are its report).
# Returns 0 if the task finished (with a PR, unless nopr), 1 otherwise.
run_task() {
  local name="$1" repo="$2" branch="$3" prompt="$4" issue="${5:-}" known_pr="${6:-}" kind="${7:-}"
  local budget=$(($(left) - 600)) # keep 10 minutes for the report
  ((budget > TASK_MAX_SECONDS)) && budget=$TASK_MAX_SECONDS
  if ((budget < 900)); then
    log "$name: under 15 minutes left before $STOP_AT; not starting"
    return 2
  fi
  prompt="${prompt//\{\{MINUTES\}\}/$((budget / 60))}"
  prompt="${prompt//\{\{DAY\}\}/$day}"
  prompt="${prompt//\{\{SKILL\}\}/$(cat "$SKILL_FILE")}"
  local out="$logdir/$name"
  printf '%s\n' "$prompt" >"$out.prompt.md"
  log "$name: Qwen Code in $repo_dir on $branch, up to $((budget / 60)) min"

  # YOLO mode (Riley's pick, Dec 9 2026): no per-command check by the model.
  # Auto mode's check was a ~6K-token side request to Qwen4 before most shell
  # commands. PolyStrata serves one conversation at a time, and the turn after
  # one often re-read the whole conversation (up to 200K tokens, minutes). The deny
  # rules in qwen-home/settings.json still apply in YOLO mode.
  # --allowed-tools stays so the shell and write_file are offered headless.
  local start rc qpid seen=0 stopped=0 i
  local result="$repo_dir/.overnight/result.md"
  start="$(now)"
  # Its own process group (setsid), so a stop also ends the tools it started.
  setsid bash -c 'cd "$1" && shift && exec "$@"' _ "$repo_dir" \
    timeout --kill-after=60 $((budget + 180)) \
    env QWEN_HOME="$QWEN_HOME_DIR" \
    qwen -p "$prompt" -m "$CODE_MODEL" --approval-mode yolo \
    --allowed-tools run_shell_command,write_file \
    --max-wall-time "${budget}s" -o json \
    </dev/null >"$out.qwen.json" 2>"$out.qwen.err" &
  qpid=$!
  # Writing result.md is the prompt's last step. Qwen Code sometimes keeps
  # running after it has answered, so give it RESULT_GRACE_SECONDS to exit
  # once the result has a status line, then stop it and count it finished.
  while kill -0 "$qpid" 2>/dev/null; do
    if ((seen == 0)) && grep -qs '^status:' "$result"; then
      seen="$(now)"
    fi
    if ((seen > 0 && $(now) - seen >= RESULT_GRACE_SECONDS)); then
      log "$name: still running $((RESULT_GRACE_SECONDS / 60)) min after writing its result; stopping it"
      kill -TERM -- "-$qpid" 2>/dev/null
      for ((i = 0; i < 30; i++)); do
        kill -0 "$qpid" 2>/dev/null || break
        sleep 1
      done
      kill -KILL -- "-$qpid" 2>/dev/null
      stopped=1
      break
    fi
    sleep 10
  done
  wait "$qpid"
  rc=$?
  ((stopped)) && rc=0
  local minutes=$((($(now) - start) / 60))
  if ((stopped)); then
    log "$name: Qwen Code stopped after $minutes min, counted as finished"
  else
    log "$name: Qwen Code exit $rc after $minutes min"
  fi

  cp "$result" "$out.result.md" 2>/dev/null

  # The PR, as GitHub sees it (not as the model says).
  local pr_url
  pr_url="$(gh pr list -R "$repo" --head "$branch" --state open --json url -q '.[0].url // empty' 2>/dev/null)"
  pr_url="${pr_url:-$known_pr}"

  local status="failed"
  [[ -r "$result" ]] && status="$(sed -n 's/^status:[[:space:]]*//p' "$result" | head -1)"
  local ok=0
  [[ $rc -eq 0 && -n "$pr_url" && "$status" == "done" ]] && ok=1
  [[ "$kind" == "nopr" && $rc -eq 0 && "$status" == "done" ]] && ok=1

  local why
  case $rc in
    0) why="finished" ;;
    55) why="hit its time limit" ;;
    53) why="hit its turn limit" ;;
    124 | 137) why="was stopped by the backstop timer" ;;
    *) why="stopped with an error (exit $rc)" ;;
  esac
  ((stopped)) && why="wrote its result but didn't exit by itself, so it was stopped"

  # Inputs for the report writer.
  local facts
  facts="$(
    echo "Task: $name in $repo"
    echo "Qwen Code $why after $minutes minutes."
    echo "Pull request on GitHub: ${pr_url:-none}"
    echo
    echo "== result.md written by the agent =="
    if [[ -r "$result" ]]; then head -c 4000 "$result"; else echo "(missing: the agent did not write it)"; fi
    echo
    echo "== commits on the branch =="
    git -C "$repo_dir" log --oneline "origin/$base..HEAD" 2>/dev/null | head -30
    echo
    echo "== files changed =="
    git -C "$repo_dir" diff --stat "origin/$base...HEAD" 2>/dev/null | tail -25
    echo
    echo "== end of Qwen Code's output =="
    jq -r 'if type=="array" then (map(select(.type=="result"))|last|.result // empty) else (.result // empty) end' \
      "$out.qwen.json" 2>/dev/null | tail -c 3000
    tail -c 1500 "$out.qwen.err" 2>/dev/null
  )"
  printf '%s\n' "$facts" >"$out.facts.txt"

  local report
  report="$(write_report "$facts")" || report=""
  if [[ -z "$report" ]]; then
    report="$(
      echo "Qwen3.6 could not write this report, so here are the raw facts."
      echo
      echo '```'
      printf '%s\n' "$facts" | head -60
      echo '```'
    )"
  fi
  report="$report

---
$report_marker $day. Qwen Code $why after $minutes min. Log: \`$logdir/$name.*\`_"

  printf '%s\n' "$report" >"$out.report.md"

  # Where the report goes: the PR, else the task's issue, else (a Cassini
  # piece with no PR) the standing "Overnight agent: Cassini plan" issue.
  local where=""
  if [[ "$kind" == "nopr" ]]; then
    : # a hunt's report is the issues it filed (logged above in result.md)
  elif [[ -n "$pr_url" ]]; then
    where="$pr_url"
    gh pr comment "$pr_url" --body "$report" >/dev/null || log "$name: could not comment on $pr_url"
  elif [[ -n "$issue" ]]; then
    where="$issue"
    gh issue comment "${issue##*#}" -R "${issue%#*}" --body "$report" >/dev/null || log "$name: could not comment on $issue"
  elif cassini_question_is_new "$result"; then
    where="$(cassini_report_issue)"
    [[ -n "$where" ]] && { gh issue comment "$where" --body "$report" >/dev/null || log "$name: could not comment on $where"; }
  fi

  if ((ok)); then
    log "$name: done${pr_url:+, $pr_url}"
    return 0
  fi
  log "$name: not done (status ${status:-none})"
  # Blocked means it is waiting on a question for Riley, not a failure.
  if [[ "$status" != "blocked" || $rc -ne 0 ]]; then
    ntfy "Overnight: $name ${status:-failed}" "Qwen Code $why.${where:+ See $where}"
  fi
  [[ "$status" == "blocked" ]] && return 3
  return 1
}

cassini_report_title="Overnight agent: Cassini plan"
cassini_report_issue() { # prints the URL of the standing issue, making it if needed
  local url
  url="$(gh issue list -R "$TASK_REPO" --state open --search "\"$cassini_report_title\" in:title" \
    --json title,url -q ".[] | select(.title == \"$cassini_report_title\") | .url" | head -1)"
  if [[ -z "$url" ]]; then
    url="$(gh issue create -R "$TASK_REPO" --title "$cassini_report_title" \
      --body "The overnight agent posts here when a night's Cassini work ends without a pull request, for example when every next roadmap piece waits on an open pick. Close this issue when you no longer need it; the agent opens a new one when it next has something to say.")"
  fi
  echo "$url"
}

cassini_question_is_new() { # result.md: false if it asks the same question as last night
  local q last_file="$HOME/overnight/last-cassini-question"
  q="$(sed -n 's/^question:[[:space:]]*//p' "$1" 2>/dev/null | head -1)"
  [[ -z "$q" || "$q" == "none" ]] && return 0
  if [[ "$q" == "$(cat "$last_file" 2>/dev/null)" ]]; then
    log "same Cassini question as last time; not posting it again"
    return 1
  fi
  printf '%s\n' "$q" >"$last_file"
  return 0
}

write_report() { # facts -> report text from Qwen3.6
  local sys body
  sys="$(cat "$PROMPTS_DIR/report.md")"
  body="$(jq -n --arg m "$REPORT_MODEL" --arg s "$sys" --arg u "$1" '{
    model: $m, max_tokens: 800, temperature: 0.3,
    chat_template_kwargs: {enable_thinking: false},
    messages: [{role: "system", content: $s}, {role: "user", content: $u}]}')"
  curl -fsS -m 600 "$POLYSTRATA_URL/v1/chat/completions" \
    -H "Authorization: Bearer $POLYSTRATA_API_KEY" -H 'Content-Type: application/json' \
    -d "$body" | jq -er '.choices[0].message.content | select(length > 0)'
}

report_marker="_Overnight agent on Minty,"

pr_feedback() { # repo, PR number: prints Riley's feedback since the agent's last report
  local repo="$1" n="$2" since
  since="$(gh pr view "$n" -R "$repo" --json comments |
    jq -r --arg m "$report_marker" '[.comments[] | select(.body | contains($m)) | .createdAt] | max // ""')"
  {
    gh pr view "$n" -R "$repo" --json comments,reviews |
      jq -c --arg m "$report_marker" '
        (.comments[] | {at: .createdAt, who: .author.login, where: "comment", body: .body}),
        (.reviews[] | select(.body != "") | {at: .submittedAt, who: .author.login, where: "review (\(.state | ascii_downcase))", body: .body})
        | select(.body | contains($m) | not)'
    gh api "repos/$repo/pulls/$n/comments" --paginate |
      jq -c '.[] | {at: .created_at, who: .user.login, where: "on \(.path) line \(.line // .original_line)", body: .body}'
  } | jq -rs --arg since "$since" '
      map(select($since == "" or .at > $since)) | sort_by(.at) | .[]
      | "\(.who), \(.where), \(.at):\n\(.body)\n"'
}

issue_comments() { # repo, issue number: prints its comments, oldest first
  gh issue view "$2" -R "$1" --json comments |
    jq -r --arg m "$report_marker" '.comments[]
      | "\(if (.body | contains($m)) then "Your earlier report" else .author.login end), \(.createdAt):\n\(.body)\n"'
}

done_count=0
failed_count=0

# ---------- feedback on open overnight PRs ----------
while IFS=$'\t' read -r -u 3 repo n title branch url; do
  [[ -z "$n" ]] && continue
  ((($(left)) < 900)) && break
  feedback="$(pr_feedback "$repo" "$n")"
  [[ -z "$feedback" ]] && continue
  log "PR $url has feedback; working on it"
  if ! prepare_repo "$repo" "$branch" existing; then
    ntfy "Overnight: feedback on $repo#$n failed" "Could not prepare $repo"
    failed_count=$((failed_count + 1))
    continue
  fi
  prompt="$(fill "$PROMPTS_DIR/revision.md" \
    "PR_URL=$url" "PR_TITLE=$title" "FEEDBACK=$feedback" \
    "WORK_REPO=$repo" "BRANCH=$branch" "BASE=$base")"
  run_task "pr-${repo##*/}-$n" "$repo" "$branch" "$prompt" "" "$url"
  case $? in
    0) done_count=$((done_count + 1)) ;;
    2) break ;;
    3) ;;
    *) failed_count=$((failed_count + 1)) ;;
  esac
done 3< <(for r in "$TASK_REPO" "$CASSINI_REPO"; do
  gh pr list -R "$r" --state open --limit 100 --json number,title,headRefName,url,createdAt |
    jq -r --arg r "$r" 'sort_by(.createdAt)[] | select(.headRefName | startswith("overnight/"))
      | [$r, .number, .title, .headRefName, .url] | @tsv'
done)

# ---------- issues ----------
while IFS=$'\t' read -r -u 3 issue_repo number title; do
  [[ -z "$number" ]] && continue
  ((($(left)) < 900)) && break
  body="$(gh issue view "$number" -R "$issue_repo" --json body -q .body)"
  # "Repo: owner/name" on its own line picks another repo; default: the
  # issue's own repo.
  work_repo="$(sed -n 's/^[[:space:]]*Repo:[[:space:]]*\([A-Za-z0-9_.-]*\/[A-Za-z0-9_.-]*\).*/\1/p' <<<"$body" | head -1)"
  work_repo="${work_repo:-$issue_repo}"
  # Nix-forge issues keep the short name; other repos' issues add the repo's
  # name, so two repos' issue numbers can't share a branch.
  tag="issue-$number"
  [[ "${issue_repo,,}" != "${TASK_REPO,,}" ]] && tag="issue-${issue_repo##*/}-$number"
  # Skip an issue that already has an open overnight PR waiting for Riley.
  # (Read into a variable first: with pipefail, grep -q stopping early could
  # make gh fail with SIGPIPE and the check come out false.)
  open_heads="$(gh pr list -R "$work_repo" --state open --json headRefName -q '.[].headRefName')"
  if grep -q "^overnight/$tag-" <<<"$open_heads"; then
    log "$issue_repo#$number: already has an open PR; skipping"
    continue
  fi
  branch="overnight/$tag-$day"
  if ! prepare_repo "$work_repo" "$branch"; then
    ntfy "Overnight: $issue_repo#$number failed" "Could not prepare $work_repo"
    failed_count=$((failed_count + 1))
    continue
  fi
  comments="$(issue_comments "$issue_repo" "$number")"
  prompt="$(fill "$PROMPTS_DIR/issue.md" \
    "NUMBER=$number" "TITLE=$title" "BODY=$body" "COMMENTS=${comments:-none}" "ISSUE_REPO=$issue_repo" \
    "WORK_REPO=$work_repo" "BRANCH=$branch" "BASE=$base")"
  run_task "$tag" "$work_repo" "$branch" "$prompt" "$issue_repo#$number"
  case $? in
    0) done_count=$((done_count + 1)) ;;
    2) break ;;
    3) ;; # blocked on a question, already posted on the issue
    *) failed_count=$((failed_count + 1)) ;;
  esac
done 3< <(list_issues)

# ---------- Cassini's plan ----------
piece=0
while ((($(left)) >= 1800)); do
  piece=$((piece + 1))
  branch="overnight/cassini-$day-$piece"
  prepare_repo "$CASSINI_REPO" "$branch" || {
    ntfy "Overnight: Cassini failed" "Could not prepare $CASSINI_REPO"
    break
  }
  open_prs="$(gh pr list -R "$CASSINI_REPO" --state open --json number,title,headRefName \
    -q '.[] | "- #\(.number) \(.title) (\(.headRefName))"')"
  answers=""
  standing="$(gh issue list -R "$TASK_REPO" --state open --search "\"$cassini_report_title\" in:title" \
    --json number,title -q ".[] | select(.title == \"$cassini_report_title\") | .number" | head -1)"
  [[ -n "$standing" ]] && answers="$(issue_comments "$TASK_REPO" "$standing")"
  prompt="$(fill "$PROMPTS_DIR/cassini.md" \
    "WORK_REPO=$CASSINI_REPO" "BRANCH=$branch" "BASE=$base" "OPEN_PRS=${open_prs:-none}" \
    "ANSWERS=${answers:-none}")"
  run_task "cassini-$piece" "$CASSINI_REPO" "$branch" "$prompt" ""
  rc=$?
  if ((rc == 0)); then
    done_count=$((done_count + 1))
    continue
  fi
  ((rc == 1)) && failed_count=$((failed_count + 1))
  # Out of time, blocked or failed: stop Cassini for tonight.
  break
done

# ---------- hunt with the time left ----------
# Read-only: run each repo's own checks and tests, file what fails as
# "overnight-found" issues. Nothing is pushed; the branch stays local.
for hunt_repo in "$TASK_REPO" "$CASSINI_REPO"; do
  ((($(left)) < 1800)) && break
  branch="overnight/hunt-$day"
  prepare_repo "$hunt_repo" "$branch" || {
    ntfy "Overnight: hunt in $hunt_repo failed" "Could not prepare $hunt_repo"
    failed_count=$((failed_count + 1))
    continue
  }
  prompt="$(fill "$PROMPTS_DIR/hunt.md" "WORK_REPO=$hunt_repo" "BRANCH=$branch" "BASE=$base")"
  run_task "hunt-${hunt_repo##*/}" "$hunt_repo" "$branch" "$prompt" "" "" nopr
  case $? in
    0) done_count=$((done_count + 1)) ;;
    2) break ;;
    *) failed_count=$((failed_count + 1)) ;;
  esac
  log "hunt-${hunt_repo##*/}: $(sed -n 's/^filed:[[:space:]]*//p' "$logdir/hunt-${hunt_repo##*/}.result.md" 2>/dev/null | head -1)"
done

log "night done: $done_count task(s) finished, $failed_count failed"

# The desktop's test emulator: stop it if a task left it running.
if command -v phone-tools >/dev/null && [[ -r "$HOME/.ssh/overnight-phone" ]]; then
  phone-tools emu stop >/dev/null 2>&1 || log "phone-tools: could not stop the emulator"
fi

# Tell the root part it may put Minty back to sleep: nobody is using it.
if is_idle; then
  : >"$runtime/overnight-agent.resuspend-ok"
fi
exit 0
