#!/usr/bin/env bash
# One night's work, run on the desktop by openhands-overnight.service:
#   1. Riley's feedback on the agent's own open pull requests,
#   2. open issues labeled "overnight" in Nix-forge and Cassini, oldest first,
#   3. Cassini's build plan with the time left,
#   4. then a hunt: run each repo's checks and file what fails,
# each task in the night copy of OpenHands, at most 2 hours, never past 8 AM.
# The agent only commits. This script pushes, opens the pull requests, waits
# for their checks (failed logs go back to the agent, at most twice), files
# issues and posts Qwen3.6's report. ntfy only on failure.
#
# Usage: overnight.sh            a night
#        overnight.sh --check    preflight and list the tasks, run nothing
set -uo pipefail
# Issue text may hold "&"; keep it literal in ${var//pattern/text}.
shopt -u patsub_replacement 2>/dev/null || true

here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"
# shellcheck source=token.sh
. "$here/token.sh"

# ---------- settings ----------
: "${TASK_REPO:=riley1802/nix-forge}"
: "${CASSINI_REPO:=riley1802/cassini}"
: "${TASK_LABEL:=overnight}"
: "${FOUND_LABEL:=overnight-found}"
: "${STOP_AT:=08:00}"
: "${TASK_MAX_SECONDS:=7200}"
: "${MIN_TASK_SECONDS:=900}"
: "${REPORT_RESERVE_SECONDS:=600}"
: "${RESULT_GRACE_SECONDS:=180}"
: "${CHECK_POLL_SECONDS:=60}"
: "${CHECK_APPEAR_SECONDS:=300}"
: "${CHECK_MAX_SECONDS:=3600}"
: "${OH_POLL_SECONDS:=10}"
: "${MODEL_WAIT_SECONDS:=600}"
: "${MODEL_WAIT_POLL:=30}"
# The ssh name the night container reaches the phone tools by; empty: none.
: "${PHONE_SSH_HOST:=}"
: "${OVERNIGHT_PHASES:=feedback issues cassini hunt}"
: "${CODE_MODEL:=openai/qwen4-35b-a3b-ista-iq3xxs-q8t-256k}"
: "${REPORT_MODEL:=qwen3.6-35b-a3b-ud-q3_k_m}"
: "${REPORT_URL:=https://rileys-minty.taile9f484.ts.net:8090}"
: "${LLM_BASE_URL:=$REPORT_URL/v1}"
: "${OPENHANDS_URL:=http://127.0.0.1:8101}"
: "${GITHUB_GIT_BASE:=https://github.com}"
: "${NTFY_URL:=https://nixos.taile9f484.ts.net:2586}"
: "${NTFY_TOPIC:=overnight}"
: "${PROMPTS_DIR:=$here/prompts}"
# The hunt's parts (hunt-parts.txt), and the share of time a hunt part gets
# (set per part by phase_hunt; 0 = no cap beyond TASK_MAX_SECONDS).
: "${HUNT_PARTS:=$here/hunt-parts.txt}"
TASK_CAP_SECONDS=0
: "${NTFY_TOKEN_FILE:=${CREDENTIALS_DIRECTORY:-}/ntfy}"
: "${OVERNIGHT_STATE:?}" "${OVERNIGHT_WORK:?}"
: "${GITHUB_TOKEN_FILE:?}" "${LLM_KEY_FILE:?}"

STATE="$OVERNIGHT_STATE"
WORK="$OVERNIGHT_WORK"
# The night container's own view of $WORK.
CONTAINER_WORK="/projects"
mode="run"
[[ "${1:-}" == "--check" ]] && mode="check"

day="$(date +%F)"
logdir="$STATE/logs/$day"
mkdir -p "$logdir" "$STATE/run" "$STATE/clones"
chmod 700 "$STATE/run"

log() { echo "$(date +%T) $*" | tee -a "$logdir/run.log" >&2; }
now() { date +%s; }

if [[ -z "${STOP_EPOCH:-}" ]]; then
  STOP_EPOCH="$(date -d "today $STOP_AT" +%s)"
  # Started by hand after 8 AM: give it until 8 AM tomorrow.
  (($(now) >= STOP_EPOCH)) && STOP_EPOCH="$(date -d "tomorrow $STOP_AT" +%s)"
fi
left() { echo $((STOP_EPOCH - $(now))); }

# One run at a time.
exec 9>"$STATE/.lock"
if ! flock -n 9; then
  log "another run is going; stopping"
  exit 0
fi

# ---------- keys ----------
read_key() { tr -d '\r\n' 2>/dev/null <"$1"; }
ntfy_token="$(sed -nE 's/^apps_token[[:space:]]*[=:][[:space:]]*//p' "$NTFY_TOKEN_FILE" 2>/dev/null | head -n 1 | tr -d '\r\n')"

ntfy() { # title, message
  [[ -n "$ntfy_token" ]] || { log "ntfy: no token"; return 0; }
  # The token goes in on stdin, so it never shows in the process list.
  printf 'header = "Authorization: Bearer %s"\n' "$ntfy_token" |
    curl -fsS -m 30 -K - -H "Title: $1" -d "$2" "$NTFY_URL/$NTFY_TOPIC" >/dev/null ||
    log "ntfy: could not post"
}

fail() { # message: report a whole-run failure and stop
  log "FAILED: $1"
  [[ "$mode" == "check" ]] || ntfy "Overnight agent failed" "$1"
  exit 1
}

GH_TOKEN="$(read_key "$GITHUB_TOKEN_FILE")" || true
llm_key="$(read_key "$LLM_KEY_FILE")" || true
# The night container's sign-in key: a file, or (in the unit) its env file.
night_key="$(read_key "${OPENHANDS_KEY_FILE:-/dev/null}")" || true
night_key="${night_key:-${LOCAL_BACKEND_API_KEY:-}}"
night_settings_key="${OH_SECRET_KEY:-}"
unset LOCAL_BACKEND_API_KEY OH_SESSION_API_KEYS_0 OH_SECRET_KEY
[[ -n "$GH_TOKEN" ]] || fail "no GitHub token. Run: pkexec openhands-keys"
[[ -n "$llm_key" ]] || fail "no PolyStrata key. Run: pkexec openhands-keys"
[[ -n "$night_key" ]] || fail "no sign-in key for the night copy"
export GH_TOKEN
trap 'rm -f "$STATE/run/"{secrets,llm-key,night-key,report.json}' EXIT
(
  umask 077
  printf '%s\n' "$GH_TOKEN" "$llm_key" "$night_key" ${ntfy_token:+"$ntfy_token"} \
    ${night_settings_key:+"$night_settings_key"} >"$STATE/run/secrets"
  printf '%s\n' "$llm_key" >"$STATE/run/llm-key"
  printf '%s\n' "$night_key" >"$STATE/run/night-key"
)

# ---------- preflight ----------
model_up() { curl -fsS -m 20 "$REPORT_URL/health" >/dev/null 2>&1; }
server_up() {
  printf 'header = "X-Session-API-Key: %s"\n' "$night_key" |
    curl -fsS -m 30 -K - "$OPENHANDS_URL/api/conversations/search?limit=1" >/dev/null 2>&1
}
# Waits out a blink (a server restarting or still loading) before giving up.
wait_for() { # a check
  local until=$(($(now) + MODEL_WAIT_SECONDS))
  [[ "$mode" == "check" ]] && until=0
  ((until > STOP_EPOCH)) && until=$STOP_EPOCH
  while ! "$1"; do
    (($(now) >= until)) && return 1
    sleep "$MODEL_WAIT_POLL"
  done
}
wait_for model_up || fail "PolyStrata does not answer at $REPORT_URL. Is Minty awake?"
wait_for server_up || fail "the night copy of OpenHands does not answer at $OPENHANDS_URL"
default_branch "$TASK_REPO" >/dev/null || fail "GitHub refused the token for $TASK_REPO"
default_branch "$CASSINI_REPO" >/dev/null || fail "GitHub refused the token for $CASSINI_REPO"
problems="$(token_problems "$TASK_REPO" night && token_problems "$CASSINI_REPO" night)"
# Only proof of a missing permission stops the night; an unclear answer is
# logged, and the night goes on.
missing="$(grep -v ': could not test ' <<<"$problems" || true)"
[[ -z "$problems" || -n "$missing" ]] || log "$problems"
[[ -z "$missing" ]] ||
  fail "the night token is not enough ($(paste -sd';' <<<"$missing")). Fix it on github.com, then run: pkexec openhands-keys"
log "preflight ok, stop at $(date -d "@$STOP_EPOCH" '+%F %R')"

# ---------- GitHub lists ----------
pages() { gh api --paginate "$1" | jq -cs 'add // []'; }

list_issues() { # oldest first, both repos: repo<TAB>number<TAB>title
  local r
  for r in "$TASK_REPO" "$CASSINI_REPO"; do
    pages "repos/$r/issues?labels=$TASK_LABEL&state=open&per_page=100" |
      jq -c --arg r "$r" '.[] | select(.pull_request == null) | {repo: $r, number, title, created_at}' ||
      exit 1
  done | jq -rs 'sort_by(.created_at, .number)[] | [.repo, .number, .title] | @tsv'
}

open_pulls() { pages "repos/$1/pulls?state=open&per_page=100"; }

if [[ "$mode" == "check" ]]; then
  tasks="$(list_issues)" || fail "could not list the tasks on GitHub"
  echo "Tonight's issues labeled $TASK_LABEL, oldest first:"
  printf '%s\n' "$tasks" | awk -F'\t' 'NF {print "  " $1 "#" $2 "\t" $3}'
  echo "Then feedback on open overnight/ pull requests, Cassini's plan, and the hunt."
  exit 0
fi

# Both repos need both labels: "overnight" (Riley's OK) and "overnight-found"
# (filed by the agent, waiting for his OK).
ensure_label() { # repo, name, color, description
  pages "repos/$1/labels?per_page=100" | jq -e --arg n "$2" 'any(.name == $n)' >/dev/null && return 0
  jq -n --arg n "$2" --arg c "$3" --arg d "$4" '{name: $n, color: $c, description: $d}' |
    gh api -X POST "repos/$1/labels" --input - >/dev/null || log "could not make the label $2 in $1"
}
for r in "$TASK_REPO" "$CASSINI_REPO"; do
  ensure_label "$r" "$TASK_LABEL" 1d76db "The overnight agent works on this (Riley's OK)"
  ensure_label "$r" "$FOUND_LABEL" 5319e7 "Filed by the overnight agent; add the overnight label to have it worked on"
done

# ---------- one task ----------
report_marker="_Overnight agent"

fill() { # template file, then NAME=value pairs
  local text kv
  text="$(cat "$1")"
  shift
  for kv in "$@"; do
    text="${text//\{\{${kv%%=*}\}\}/${kv#*=}}"
  done
  printf '%s\n' "$text"
}

agent_file() { python3 -B "$here/saferead.py" read "$WORK/$(folder_name "$1")" "$2"; }

result_line() { sed -n "s/^$1:[[:space:]]*//p" <<<"$result" | head -1; }

# Runs the agent once. Sets: rc, result, pr_title, pr_body, used (adds to it).
run_agent() { # name, repo, prompt, budget
  local name="$1" repo="$2" budget="$4" folder start pr
  folder="$(folder_name "$repo")"
  local prompt="$3"
  prompt="${prompt//\{\{MINUTES\}\}/$((budget / 60))}"
  prompt="${prompt//\{\{DAY\}\}/$day}"
  printf '%s\n' "$prompt" >"$logdir/$name.prompt.md"
  log "$name: agent on $repo, up to $((budget / 60)) min"
  start="$(now)"
  local phone=()
  # Screen testing is for app work; other tasks are spared its long tool list.
  [[ -n "$PHONE_SSH_HOST" && "${repo,,}" == "${CASSINI_REPO,,}" ]] &&
    phone=(--phone-host "$PHONE_SSH_HOST")
  python3 -B "$here/oh_run.py" "${phone[@]}" --url "$OPENHANDS_URL" --key-file "$STATE/run/night-key" \
    --llm-key-file "$STATE/run/llm-key" --model "$CODE_MODEL" --base-url "$LLM_BASE_URL" \
    --workdir "$CONTAINER_WORK/$folder" --prompt-file "$logdir/$name.prompt.md" \
    --budget "$budget" --grace "$RESULT_GRACE_SECONDS" --poll "$OH_POLL_SECONDS" \
    --result "$WORK/$folder/.overnight/result.md" \
    >"$logdir/$name.agent.json" 2> >(tee -a "$logdir/run.log" >&2)
  rc=$?
  used=$((used + $(now) - start))
  log "$name: agent exit $rc after $((($(now) - start) / 60)) min"
  result="$(agent_file "$repo" .overnight/result.md)" || result=""
  pr="$(agent_file "$repo" .overnight/pr.md)" || pr=""
  pr_title="$(head -n 1 <<<"$pr" | sed 's/^#*[[:space:]]*//')"
  pr_body="$(tail -n +2 <<<"$pr" | sed '/./,$!d')"
  printf '%s\n' "$result" >"$logdir/$name.result.md"
  file_found "$name" "$repo"
}

# Files .overnight/found/*.md as "overnight-found" issues, skipping titles that
# already have an issue, open or closed.
file_found() { # name, repo
  local folder file text title body known url filed=0
  folder="$WORK/$(folder_name "$2")"
  known=""
  while IFS= read -r -u 6 file; do
    [[ "$file" == *.md ]] || continue
    ((filed >= 10)) && { log "$1: more than 10 found items; the rest were not filed"; break; }
    text="$(agent_file "$2" ".overnight/found/$file")" || continue
    title="$(head -n 1 <<<"$text" | sed 's/^#*[[:space:]]*//' | cut -c1-200)"
    [[ -n "$title" ]] || continue
    title="$(redact "$title")"
    body="$(redact "$(tail -n +2 <<<"$text" | sed '/./,$!d')")"
    if [[ -z "$known" ]]; then
      known="$(pages "repos/$2/issues?state=all&per_page=100" | jq -c '[.[].title | ascii_downcase]')" ||
        { log "$1: could not list issues; nothing filed"; return; }
    fi
    if jq -e --arg t "$title" 'index($t | ascii_downcase) != null' <<<"$known" >/dev/null; then
      log "$1: already an issue: $title"
      continue
    fi
    url="$(jq -n --arg t "$title" --arg l "$FOUND_LABEL" \
      --arg b "$body

Filed by the overnight agent, $day. Add the $TASK_LABEL label to have it worked on." \
      '{title: $t, body: $b, labels: [$l]}' |
      gh api -X POST "repos/$2/issues" --input - | jq -er .html_url)" || continue
    log "$1: filed $url"
    known="$(jq -c --arg t "$title" '. + [$t | ascii_downcase]' <<<"$known")"
    filed=$((filed + 1))
  done 6< <(python3 -B "$here/saferead.py" list "$folder" .overnight/found 2>/dev/null)
}

# Publishes what the agent committed. Sets: pr_url, refused, sha.
send() { # name, repo, branch, base, issue, known PR URL
  local repo="$2" branch="$3" base="$4" issue="$5" known="$6" since out body
  refused=""
  sha=""
  since="$base"
  [[ -n "$known" ]] && since="$branch"
  # Minty asleep or PolyStrata down mid-task: push nothing half done.
  if ((lost)); then
    refused="the model stopped answering, so the unfinished work was not pushed"
    keep_unfinished "$repo" "$branch" "$since" &&
      refused="$refused; it is kept on the desktop as refs/unfinished/$branch"
    return
  fi
  if ! collect_branch "$repo" "$branch"; then
    refused="the agent's branch $branch could not be read"
    return
  fi
  new_commits "$repo" "$branch" "$since" || return 0
  if [[ -z "$pr_title" && -z "$known" ]]; then
    refused="there are commits but no .overnight/pr.md, so no pull request was opened"
    return
  fi
  body="$pr_body"
  if [[ -n "$issue" && -n "$pr_title" && "$body" != *"Closes $issue"* ]]; then
    body="$body

Closes $issue"
  fi
  if out="$(publish "$repo" "$branch" overnight "$base" "$pr_title" "$body" 2>>"$logdir/run.log")"; then
    pr_url="$out"
    sha="$(cgit -C "$(clean_dir "$repo")" rev-parse "refs/collected/$branch")"
    log "$1: published $pr_url"
  else
    refused="$out"
    log "$1: not published: $out"
  fi
}

write_report() { # facts -> report text from Qwen3.6
  local reply
  jq -n --arg m "$REPORT_MODEL" --arg s "$(cat "$PROMPTS_DIR/report.md")" --arg u "$1" '{
    model: $m, max_tokens: 800, temperature: 0.3,
    chat_template_kwargs: {enable_thinking: false},
    messages: [{role: "system", content: $s}, {role: "user", content: $u}]}' >"$STATE/run/report.json"
  reply="$(printf 'header = "Authorization: Bearer %s"\n' "$llm_key" |
    curl -fsS -m 600 -K - -H 'Content-Type: application/json' \
      -d "@$STATE/run/report.json" "$REPORT_URL/v1/chat/completions")" || return 1
  jq -er '.choices[0].message.content | select(length > 0)' <<<"$reply"
}

comment() { # repo, issue or PR number, text
  jq -n --arg b "$(redact "$3")" '{body: $b}' |
    gh api -X POST "repos/$1/issues/$2/comments" --input - >/dev/null || log "could not comment on $1#$2"
}

cassini_report_title="Overnight agent: Cassini plan"
cassini_standing() { # number of the standing issue, if any
  pages "repos/$TASK_REPO/issues?state=open&per_page=100" |
    jq -r --arg t "$cassini_report_title" 'map(select(.pull_request == null and .title == $t)) | .[0].number // empty'
}

cassini_question_is_new() { # false if it asks the same question as last night
  local q
  q="$(result_line question)"
  [[ -z "$q" || "$q" == "none" ]] && return 0
  if [[ "$q" == "$(cat "$STATE/last-cassini-question" 2>/dev/null)" ]]; then
    log "same Cassini question as last time; not posting it again"
    return 1
  fi
  printf '%s\n' "$q" >"$STATE/last-cassini-question"
}

# Sets lost if the agent run failed because the model went away, and waits for
# it to come back; model_gone if it does not.
model_gone=0
lost=0
note_outage() {
  lost=0
  ((rc == 0)) && return
  model_up && return
  lost=1
  wait_for model_up || model_gone=1
}

# Runs one task to the end: agent, publish, checks and fixes, report.
# kind: pr (a pull request is expected), update (feedback on one), nopr (a
# hunt: nothing is pushed). Returns 0 done, 1 failed, 2 no time, 3 blocked.
run_task() { # name, repo, branch, base, kind, prompt, issue, known PR URL
  local name="$1" repo="$2" branch="$3" base="$4" kind="$5" prompt="$6" issue="$7" known="$8"
  local budget used=0 rc result pr_title pr_body pr_url="$8" refused="" sha="" checks="" rounds=0
  budget=$(($(left) - REPORT_RESERVE_SECONDS))
  ((budget > TASK_MAX_SECONDS)) && budget=$TASK_MAX_SECONDS
  ((TASK_CAP_SECONDS > 0 && budget > TASK_CAP_SECONDS)) && budget=$TASK_CAP_SECONDS
  if ((budget < MIN_TASK_SECONDS)); then
    log "$name: too little time left before $STOP_AT; not starting"
    return 2
  fi

  run_agent "$name" "$repo" "$prompt" "$budget"
  note_outage
  local first_rc=$rc first_status
  first_status="$(result_line status)"
  [[ "$kind" == "nopr" ]] || send "$name" "$repo" "$branch" "$base" "$issue" "$known"

  while [[ -n "$sha" ]]; do
    log "$name: waiting for the checks on ${sha:0:8}"
    checks="$(wait_for_checks "$repo" "$sha")"
    log "$name: checks $checks"
    [[ "$checks" == "failed" ]] && ((rounds < 2)) || break
    # Agent time counts toward the task's two hours; waiting does not.
    budget=$(($(left) - REPORT_RESERVE_SECONDS))
    ((budget > TASK_MAX_SECONDS - used)) && budget=$((TASK_MAX_SECONDS - used))
    ((TASK_CAP_SECONDS > 0 && budget > TASK_CAP_SECONDS - used)) && budget=$((TASK_CAP_SECONDS - used))
    ((budget < MIN_TASK_SECONDS)) && break
    failed_logs "$repo" "$sha" "$logdir/$name.checks.log"
    fresh_clone "$repo" "$branch" "$base" existing || break
    rounds=$((rounds + 1))
    run_agent "$name-fix$rounds" "$repo" "$(fill "$PROMPTS_DIR/checkfix.md" \
      "PR_URL=$pr_url" "WORK_REPO=$repo" "BRANCH=$branch" "BASE=$base" \
      "LOGS=$(cat "$logdir/$name.checks.log")")" "$budget"
    note_outage
    local before="$sha"
    send "$name" "$repo" "$branch" "$base" "" "$pr_url"
    # Nothing new pushed: the old verdict stands.
    [[ -n "$sha" && "$sha" != "$before" ]] || break
  done

  local status why checks_line=""
  status="$(result_line status)"
  status="${status:-failed}"
  case $first_rc in
    0) why="finished" ;;
    55) why="hit its time limit" ;;
    *) why="stopped with an error" ;;
  esac
  case "$checks" in
    passed) checks_line="Checks: passed$( ((rounds)) && echo " after $rounds fix round(s)")." ;;
    failed) checks_line="Checks: still failing after $rounds fix round(s)." ;;
    running) checks_line="Checks: still running when I stopped waiting." ;;
    none) checks_line="Checks: none ran." ;;
    unknown) checks_line="Checks: GitHub could not be asked." ;;
  esac
  [[ -n "$refused" ]] && status="blocked"

  local ok=0
  [[ $first_rc -eq 0 && "${first_status:-}" == "done" && -z "$refused" && "$checks" != "failed" ]] &&
    { [[ -n "$pr_url" || "$kind" == "nopr" ]] && ok=1; }

  local facts report where=""
  facts="$(
    echo "Task: $name in $repo. The agent $why."
    echo "Pull request: ${pr_url:-none}. ${checks_line:-}"
    [[ -n "$refused" ]] && echo "Not published: $refused"
    echo "== result.md written by the agent =="
    if [[ -n "$result" ]]; then head -c 4000 <<<"$result"; else echo "(missing)"; fi
    if [[ "$kind" != "nopr" ]]; then
      echo "== commits and files =="
      cgit -C "$(clean_dir "$repo")" log --oneline "refs/heads/$base..refs/collected/$branch" 2>/dev/null | head -30
      cgit -C "$(clean_dir "$repo")" diff --no-ext-diff --stat "refs/heads/$base...refs/collected/$branch" 2>/dev/null | tail -25
    fi
  )"
  facts="$(redact "$facts")"
  report="$(write_report "$facts")" ||
    report="Qwen3.6 could not write this report, so here are the raw facts.

\`\`\`
$(head -40 <<<"$facts")
\`\`\`"
  report="$report
${checks_line:+
$checks_line}${refused:+
Not published (blocked): $refused}

---
$report_marker, $day. The agent $why. Log on the desktop: \`$logdir/$name.*\`_"
  printf '%s\n' "$report" >"$logdir/$name.report.md"

  # The report goes on the PR, else the task's issue, else (a Cassini piece)
  # the standing Cassini issue. A hunt's report is the issues it filed.
  if [[ "$kind" == "nopr" ]]; then
    :
  elif [[ -n "$pr_url" ]]; then
    where="$pr_url"
    comment "$repo" "${pr_url##*/}" "$report"
  elif [[ -n "$issue" ]]; then
    where="$issue"
    comment "${issue%#*}" "${issue##*#}" "$report"
  elif cassini_question_is_new; then
    local number
    number="$(cassini_standing)"
    [[ -n "$number" ]] || number="$(jq -n --arg t "$cassini_report_title" \
      --arg b "The overnight agent posts here when a night's Cassini work ends without a pull request. Close this issue when you no longer need it." \
      '{title: $t, body: $b}' | gh api -X POST "repos/$TASK_REPO/issues" --input - | jq -r .number)"
    [[ -n "$number" ]] && { where="$TASK_REPO#$number"; comment "$TASK_REPO" "$number" "$report"; }
  fi

  if ((ok)); then
    log "$name: done${pr_url:+, $pr_url}"
    return 0
  fi
  log "$name: not done (status $status)"
  if ((model_gone)) || ! wait_for model_up || ! server_up; then
    ntfy "Overnight agent stopped" "The model or the night server stopped answering during $name. No more tasks tonight."
    exit 1
  fi
  # Blocked on a question is waiting for Riley, not a failure.
  if [[ "$status" == "blocked" && $first_rc -eq 0 && "$checks" != "failed" ]]; then
    [[ -n "$refused" ]] && ntfy "Overnight: $name not published" "$refused${where:+ ($where)}"
    return 3
  fi
  ntfy "Overnight: $name $status" "The agent $why. ${checks_line} ${where:+See $where}"
  return 1
}

# ---------- the night ----------
done_count=0
failed_count=0
tally() { # exit status of run_task; returns 1 when the time is up
  case $1 in
    0) done_count=$((done_count + 1)) ;;
    2) return 1 ;;
    3) ;;
    *) failed_count=$((failed_count + 1)) ;;
  esac
}

cannot_prepare() { # what
  ntfy "Overnight: $1 failed" "Could not prepare the repository"
  failed_count=$((failed_count + 1))
}

pr_feedback() { # repo, PR number: Riley's notes since the agent's last report
  local repo="$1" n="$2" comments since
  comments="$(pages "repos/$repo/issues/$n/comments?per_page=100")" || return 1
  since="$(jq -r --arg m "$report_marker" '[.[] | select(.body | contains($m)) | .created_at] | max // ""' <<<"$comments")"
  {
    jq -c '.[] | {at: .created_at, who: .user.login, where: "comment", body}' <<<"$comments"
    pages "repos/$repo/pulls/$n/reviews?per_page=100" |
      jq -c '.[] | select((.body // "") != "") | {at: .submitted_at, who: .user.login, where: "review", body}'
    pages "repos/$repo/pulls/$n/comments?per_page=100" |
      jq -c '.[] | {at: .created_at, who: .user.login, where: "on \(.path) line \(.line // .original_line)", body}'
  } | jq -rs --arg since "$since" --arg m "$report_marker" --arg owner "${repo%%/*}" '
    map(select((.who | ascii_downcase) == ($owner | ascii_downcase)
      and (.body | contains($m) | not)
      and ($since == "" or .at > $since)))
    | sort_by(.at) | .[] | "\(.who), \(.where), \(.at):\n\(.body)\n"'
}

phase_feedback() {
  local r n title branch base url feedback logs prompt sha checks
  while IFS=$'\t' read -r -u 3 r n branch base url title; do
    ((($(left)) < MIN_TASK_SECONDS)) && break
    feedback="$(pr_feedback "$r" "$n")"
    [[ -n "$feedback" ]] || continue
    log "$url has feedback"
    fresh_clone "$r" "$branch" "$base" existing || { cannot_prepare "feedback on $r#$n"; continue; }
    sha="$(cgit -C "$(clean_dir "$r")" rev-parse "refs/heads/$branch")"
    logs="none"
    checks="$(CHECK_APPEAR_SECONDS=0 CHECK_MAX_SECONDS=0 wait_for_checks "$r" "$sha")"
    if [[ "$checks" == "failed" ]]; then
      failed_logs "$r" "$sha" "$logdir/pr-$n.checks.log"
      logs="$(cat "$logdir/pr-$n.checks.log")"
    fi
    prompt="$(fill "$PROMPTS_DIR/revision.md" "PR_URL=$url" "PR_TITLE=$title" \
      "WORK_REPO=$r" "BRANCH=$branch" "BASE=$base" "FEEDBACK=$feedback" "LOGS=$logs")"
    run_task "pr-${r##*/}-$n" "$r" "$branch" "$base" update "$prompt" "" "$url"
    tally $? || break
  done 3< <(for r in "$TASK_REPO" "$CASSINI_REPO"; do
    open_pulls "$r" | jq -r --arg r "$r" '.[] | select(.head.ref | startswith("overnight/"))
      | [$r, .number, .head.ref, .base.ref, .html_url, .title] | @tsv'
  done)
}

phase_issues() {
  local issue_repo number title body work tag branch base comments prompt
  while IFS=$'\t' read -r -u 3 issue_repo number title; do
    ((($(left)) < MIN_TASK_SECONDS)) && break
    body="$(gh api "repos/$issue_repo/issues/$number" | jq -r '.body // ""')" ||
      { cannot_prepare "$issue_repo#$number"; continue; }
    # "Repo: owner/name" on its own line sends the work to the other repo.
    work="$(sed -n 's/^[[:space:]]*Repo:[[:space:]]*\([A-Za-z0-9_.-]*\/[A-Za-z0-9_.-]*\).*/\1/p' <<<"$body" | head -1)"
    case "${work,,}" in
      "${CASSINI_REPO,,}") work="$CASSINI_REPO" ;;
      "${TASK_REPO,,}") work="$TASK_REPO" ;;
      *) work="$issue_repo" ;;
    esac
    # Two repos' issue numbers must not share a branch.
    tag="issue-$number"
    [[ "$issue_repo" != "$TASK_REPO" ]] && tag="issue-${issue_repo##*/}-$number"
    if open_pulls "$work" | jq -e --arg p "overnight/$tag-" 'any(.head.ref | startswith($p))' >/dev/null; then
      log "$issue_repo#$number: already has an open PR; skipping"
      continue
    fi
    branch="overnight/$tag-$day"
    base="$(default_branch "$work")" && fresh_clone "$work" "$branch" "$base" ||
      { cannot_prepare "$issue_repo#$number"; continue; }
    comments="$(pages "repos/$issue_repo/issues/$number/comments?per_page=100" |
      jq -r --arg m "$report_marker" '.[]
        | "\(if (.body | contains($m)) then "Your earlier report" else .user.login end), \(.created_at):\n\(.body)\n"')"
    prompt="$(fill "$PROMPTS_DIR/issue.md" "NUMBER=$number" "TITLE=$title" "ISSUE_REPO=$issue_repo" \
      "WORK_REPO=$work" "BRANCH=$branch" "BASE=$base" "BODY=$body" "COMMENTS=${comments:-none}")"
    run_task "$tag" "$work" "$branch" "$base" pr "$prompt" "$issue_repo#$number" ""
    tally $? || break
  done 3< <(list_issues)
}

phase_cassini() {
  local piece=0 branch base prs answers standing prompt rc
  while ((($(left)) >= 1800)); do
    piece=$((piece + 1))
    branch="overnight/cassini-$day-$piece"
    base="$(default_branch "$CASSINI_REPO")" && fresh_clone "$CASSINI_REPO" "$branch" "$base" ||
      { cannot_prepare "Cassini"; break; }
    prs="$(open_pulls "$CASSINI_REPO" | jq -r '.[] | "- #\(.number) \(.title) (\(.head.ref))"')"
    answers=""
    standing="$(cassini_standing)"
    [[ -n "$standing" ]] && answers="$(pages "repos/$TASK_REPO/issues/$standing/comments?per_page=100" |
      jq -r '.[] | "\(.user.login), \(.created_at):\n\(.body)\n"')"
    prompt="$(fill "$PROMPTS_DIR/cassini.md" "WORK_REPO=$CASSINI_REPO" "BRANCH=$branch" \
      "BASE=$base" "OPEN_PRS=${prs:-none}" "ANSWERS=${answers:-none}")"
    run_task "cassini-$piece" "$CASSINI_REPO" "$branch" "$base" pr "$prompt" "" ""
    rc=$?
    tally $rc
    # Out of time, blocked or failed: stop Cassini for tonight.
    ((rc == 0)) || break
  done
}

trim() { # strips spaces at both ends
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  printf '%s' "${s%"${s##*[![:space:]]}"}"
}

phase_hunt() {
  # One task per part in hunt-parts.txt, each with an equal share of the time
  # still left; a part that ends early leaves its time to the next.
  local line key part checks r branch base n=0 total
  local -a parts=()
  while IFS= read -r line; do
    [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
    IFS='|' read -r key part checks <<<"$line"
    key="$(trim "$key")" part="$(trim "$part")" checks="$(trim "$checks")"
    case "${key,,}" in
      nix-forge) r="$TASK_REPO" ;;
      cassini) r="$CASSINI_REPO" ;;
      *) log "hunt-parts.txt: unknown repo '$key' in: $line"; continue ;;
    esac
    if [[ ! "$part" =~ ^[A-Za-z0-9-]+$ || -z "$checks" ]]; then
      log "hunt-parts.txt: skipped a line that is not repo | part | checks: $line"
      continue
    fi
    parts+=("$r|$part|$checks")
  done <"$HUNT_PARTS"
  total=${#parts[@]}
  for line in "${parts[@]}"; do
    IFS='|' read -r r part checks <<<"$line"
    TASK_CAP_SECONDS=$(((($(left)) - (total - n) * REPORT_RESERVE_SECONDS) / (total - n)))
    n=$((n + 1))
    branch="overnight/hunt-$day-$part"
    base="$(default_branch "$r")" && fresh_clone "$r" "$branch" "$base" ||
      { cannot_prepare "the hunt's $part part in $r"; continue; }
    run_task "hunt-${r##*/}-$part" "$r" "$branch" "$base" nopr \
      "$(fill "$PROMPTS_DIR/hunt.md" "WORK_REPO=$r" "BRANCH=$branch" "BASE=$base" "PART=$part" "CHECKS=$checks")" "" ""
    tally $? || break
  done
  TASK_CAP_SECONDS=0
}

for phase in $OVERNIGHT_PHASES; do
  "phase_$phase"
done

log "night done: $done_count task(s) finished, $failed_count failed"
exit 0
