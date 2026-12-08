# AV1 loop: converts the movie library to AV1 on the CPU (SVT-AV1), one
# movie at a time, and replaces each original only after the new file passes
# every check. The original is then gone for good (Riley's pick, Dec 8 2026:
# "Delete right away"); there is no hold folder.
#
# Settings come from the environment (set by av1-loop.nix):
#   LIBRARY      movie library to convert
#   WORK         folder for the encode in progress; must be on the same file
#                system as LIBRARY, so the swap is a rename
#   STATE        log, lists, status (world-readable, for the report workflow)
#   PRESET, CRF  SVT-AV1 settings
#   CODECS       source video codecs to convert, space-separated (ffprobe names)
#   MIN_SIZE     skip files smaller than this (find -size), so extras and
#                samples are left alone
#   MIN_AGE      skip files changed in the last this-many minutes (Radarr may
#                still be importing them)
#   HOURS        "" to run at any hour, or "S-E" (24-hour, local time) to only
#                start a movie from hour S up to, not including, hour E
#   LIMIT        stop after this many movies in total (done.tsv); 0 = no limit
#   MAX_TRIES    a movie whose encode was cut off this many times (power loss,
#                crash) goes on the skip list
#   NTFY_URL, NTFY_TOPIC  where a failure is posted; the token is the
#                credential "ntfy" (systemd LoadCredential)
#   DRY_RUN      1 = only write candidates.tsv and exit
#
# Files in STATE:
#   done.tsv        converted: date, path, old codec, old MiB, new MiB, minutes
#   skip.tsv        never tried again: date, path, size, reason. A file Radarr
#                   replaces (new size) is tried again.
#   cutoffs.tsv     path, size, encodes cut off by a crash or power loss
#                   (tries.tsv before Dec 8 2026 also counted script errors,
#                   so it is not read any more)
#   candidates.tsv  what is left: path, codec, MiB (written every run)
#   swap.journal    only exists during the rename; read at the next start
#   status.txt      what it is doing now
#   progress.txt    ffmpeg progress of the current encode
#   service.log     everything it prints

set -euo pipefail

: "${LIBRARY:?}" "${WORK:?}" "${STATE:?}" "${PRESET:?}" "${CRF:?}" "${CODECS:?}"
: "${MIN_SIZE:?}" "${MIN_AGE:?}" "${LIMIT:?}" "${MAX_TRIES:?}"
HOURS=${HOURS:-}
DRY_RUN=${DRY_RUN:-0}
NTFY_URL=${NTFY_URL:-}
NTFY_TOPIC=${NTFY_TOPIC:-}

DONE="$STATE/done.tsv"
SKIP="$STATE/skip.tsv"
TRIES="$STATE/cutoffs.tsv"
JOURNAL="$STATE/swap.journal"
touch "$DONE" "$SKIP" "$TRIES"
rm -f "$STATE/tries.tsv"

# Each line goes to service.log (the runner cannot read the journal) and to
# the journal. Printing never stops the run, even with nowhere to print.
log() {
  local line
  line="$(date '+%F %T') $*"
  printf '%s\n' "$line" >> "$STATE/service.log"
  printf '%s\n' "$line" 2> /dev/null || true
}
status() { printf '%s %s\n' "$(date '+%F %T')" "$*" > "$STATE/status.txt"; }
mib() { awk -v b="$1" 'BEGIN {printf "%.0f", b / 1048576}'; }

# Post to ntfy. Never fails the run: a missing token or a down server is
# only logged.
alert() {
  local title=$1 body=$2 token=""
  log "ALERT: $title: $body"
  if [[ -z $NTFY_URL || -z $NTFY_TOPIC || -z ${CREDENTIALS_DIRECTORY:-} ]]; then return 0; fi
  token=$(sed -nE 's/^apps_token[[:space:]]*[=:][[:space:]]*//p' "$CREDENTIALS_DIRECTORY/ntfy" 2>/dev/null | head -n 1 | tr -d '\r\n') || true
  if [[ -z $token ]]; then
    log "no apps_token in the ntfy credential; alert not sent"
    return 0
  fi
  curl --fail --silent --show-error --max-time 15 --retry 3 \
    -H @<(printf 'Authorization: Bearer %s\n' "$token") \
    -H "Title: $title" -H "Priority: high" -H "Tags: warning" \
    --data-binary "$body" "$NTFY_URL/$NTFY_TOPIC" > /dev/null || log "could not post the alert to ntfy"
}

# One encode at a time, even if the unit is started twice.
exec 9> "$STATE/lock"
if ! flock -n 9; then
  log "another run holds the lock; exiting"
  exit 0
fi

current=""      # source being converted
current_key=""  # its path<TAB>size in cutoffs.tsv

# A stop (deploy, shutdown, systemctl stop) is not the movie's fault, so it
# does not count as a try. A power loss or kernel crash skips this trap and
# counts.
on_term() {
  trap '' PIPE
  status "stopped"
  if [[ -n $current_key ]]; then untry "$current_key"; fi
  log "stopped${current:+ during $current}; it starts over at the next run"
  exit 0
}
# An error in this script is not the movie's fault either, so it does not
# count as a try; the next run starts the movie over.
on_exit() {
  local rc=$?
  if (( rc != 0 )); then
    if [[ -n $current_key ]]; then untry "$current_key" || true; fi
    alert "AV1 loop stopped with an error" "Exit $rc${current:+ while on $current}. Last lines: $(tail -n 5 "$STATE/service.log" | tail -c 900)"
    status "error (exit $rc)"
  fi
}
trap on_term TERM INT
trap on_exit EXIT
# Names the command that stopped the run, so the alert says why. Only to the
# file: some functions run inside $(...), where stdout is the result.
err_rc=0
trap 'err_rc=$?; printf "%s error: line %s exited %s: %s\n" "$(date "+%F %T")" "$LINENO" "$err_rc" "$BASH_COMMAND" >> "$STATE/service.log"' ERR

# cutoffs.tsv: key<TAB>count, key = path<TAB>size.
tries_of() { awk -F'\t' -v p="$1" -v s="$2" '$1 == p && $2 == s {print $3; f = 1} END {if (!f) print 0}' "$TRIES"; }
set_tries() {
  local p=$1 s=$2 n=$3
  awk -F'\t' -v OFS='\t' -v p="$p" -v s="$s" '!($1 == p && $2 == s)' "$TRIES" > "$TRIES.new"
  if (( n > 0 )); then printf '%s\t%s\t%s\n' "$p" "$s" "$n" >> "$TRIES.new"; fi
  mv -f "$TRIES.new" "$TRIES"
}
untry() {
  local p s
  IFS=$'\t' read -r p s <<< "$1"
  set_tries "$p" "$s" 0
}
skipped() { awk -F'\t' -v p="$1" -v s="$2" '$2 == p && $3 == s {f = 1} END {exit !f}' "$SKIP"; }
skip() {
  printf '%s\t%s\t%s\t%s\n' "$(date -Is)" "$1" "$2" "$3" >> "$SKIP"
  set_tries "$1" "$2" 0
  log "skipped for good: $1 ($3)"
}

in_hours() {
  [[ -z $HOURS ]] && return 0
  local s=${HOURS%-*} e=${HOURS#*-} h
  h=$((10#$(date +%H)))
  s=$((10#$s))
  e=$((10#$e))
  if (( s < e )); then (( h >= s && h < e )); else (( h >= s || h < e )); fi
}

# Stream counts by type, ignoring data streams (they are not copied).
counts() {
  ffprobe -v error -show_entries stream=codec_type -of csv=p=0 "$1" |
    awk '$1 != "data" {c[$1]++} END {printf "v%d a%d s%d t%d", c["video"], c["audio"], c["subtitle"], c["attachment"]}'
}
duration() { ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 "$1"; }

# Index of the main picture among the video streams (skips cover art), and
# its codec, from one ffprobe call. Prints "index codec dovi".
main_video() {
  ffprobe -v error -select_streams v \
    -show_entries stream=codec_name:stream_disposition=attached_pic:stream_side_data=side_data_type \
    -of json "$1" |
    jq -r '[.streams | to_entries[] | select((.value.disposition.attached_pic // 0) == 0)][0]
           | if . == null then "none none no" else
             "\(.key) \(.value.codec_name) \(if ([.value.side_data_list[]?.side_data_type] | map(ascii_downcase) | any(test("dovi"))) then "yes" else "no" end)" end'
}

# Checks a finished encode against its source. Prints why it failed, or
# nothing.
verify() {
  local src=$1 new=$2 d1 d2 c1 c2 v err
  d1=$(duration "$src")
  d2=$(duration "$new")
  if ! awk -v a="$d1" -v b="$d2" 'BEGIN {d = a - b; if (d < 0) d = -d; exit !(d <= 1)}'; then
    echo "length differs: ${d1}s before, ${d2}s after"
    return
  fi
  c1=$(counts "$src")
  c2=$(counts "$new")
  if [[ $c1 != "$c2" ]]; then
    echo "track counts differ: $c1 before, $c2 after"
    return
  fi
  read -r _ v _ <<< "$(main_video "$new")"
  if [[ $v != av1 ]]; then
    echo "new file's video is $v, not av1"
    return
  fi
  # A full decode of picture and sound; any error message fails it.
  err=$(ffmpeg -nostdin -hide_banner -v error -i "$new" -map 0:v -map '0:a?' -f null - 2>&1 | head -c 600) || err="decoder exited with an error. $err"
  if [[ -n $err ]]; then
    echo "decode errors: $err"
    return
  fi
}

# The rename is the only moment the library changes. The journal says which
# rename was under way if the machine dies in the middle of it.
recover() {
  [[ -f $JOURNAL ]] || return 0
  local src new
  { read -r src; read -r new; } < "$JOURNAL"
  if [[ -f $new ]]; then
    rm -f "$new"
    log "recovered: the swap for $src never happened; the original is untouched and will be tried again"
  else
    local v
    read -r _ v _ <<< "$(main_video "$src" 2>/dev/null || echo "x none x")"
    if [[ $v == av1 ]]; then
      printf '%s\t%s\t?\t?\t%s\t?\n' "$(date -Is)" "$src" "$(mib "$(stat -c %s "$src")")" >> "$DONE"
      log "recovered: the swap for $src finished before the stop"
    else
      alert "AV1 loop: check a movie" "A swap was cut off and $src is not AV1 (video: $v). Look at it by hand."
    fi
  fi
  rm -f "$JOURNAL"
}

mkdir -p "$WORK"
recover
# Half-finished encodes from a stop or crash.
find "$WORK" -maxdepth 1 -type f -name 'encoding-*' -delete

# What is left to convert, biggest first (the most space back soonest).
list="$STATE/candidates.tsv"
: > "$list.new"
while IFS= read -r -u 3 -d '' f; do
  size=$(stat -c %s "$f")
  if skipped "$f" "$size"; then continue; fi
  read -r _ codec dovi <<< "$(main_video "$f" 2>/dev/null || echo "x none no")"
  [[ " $CODECS " == *" $codec "* ]] || continue
  if [[ $dovi == yes ]]; then
    skip "$f" "$size" "Dolby Vision would be lost"
    continue
  fi
  printf '%s\t%s\t%s\n' "$f" "$codec" "$(mib "$size")" >> "$list.new"
done 3< <(find "$LIBRARY" -type f \( -iname '*.mkv' -o -iname '*.mp4' -o -iname '*.m4v' \) \
  -size +"$MIN_SIZE" -mmin +"$MIN_AGE" -print0)
sort -t$'\t' -k3,3nr "$list.new" > "$list"
rm -f "$list.new"
log "run started: $(wc -l < "$list") movies left to convert (codecs: $CODECS; CRF $CRF, preset $PRESET)"

if [[ $DRY_RUN == 1 ]]; then
  status "dry run: $(wc -l < "$list") movies left"
  exit 0
fi

converted=0
while IFS=$'\t' read -r -u 4 src codec _; do
  if (( LIMIT > 0 )) && (( $(wc -l < "$DONE") >= LIMIT )); then
    log "limit of $LIMIT movies reached; raise or clear 'limit' in Nix to go on"
    status "paused: limit of $LIMIT reached"
    break
  fi
  if ! in_hours; then
    log "outside the hours $HOURS; the next run goes on"
    status "waiting for the hours $HOURS"
    break
  fi
  [[ -f $src ]] || continue

  size=$(stat -c %s "$src")
  mtime=$(stat -c %Y "$src")
  n=$(tries_of "$src" "$size")
  if (( n >= MAX_TRIES )); then
    skip "$src" "$size" "encode was cut off $n times"
    alert "AV1 loop skipped a movie" "$src: its encode was cut off $n times (crash or power loss). It stays as it is."
    continue
  fi
  set_tries "$src" "$size" $((n + 1))
  current=$src
  current_key=$(printf '%s\t%s' "$src" "$size")

  read -r vidx _ _ <<< "$(main_video "$src")"
  ext=${src##*.}
  ext=${ext,,}
  extra=()
  if [[ $ext == mkv ]]; then
    fmt=matroska
  else
    fmt=mp4
    extra=(-movflags +faststart)
  fi
  tmp="$WORK/encoding-$$.$ext"

  log "converting ($codec, $(mib "$size") MiB): $src"
  status "converting: $src (started $(date '+%F %T'))"
  t0=$(date +%s)
  if ! SVT_LOG=1 ffmpeg -nostdin -hide_banner -loglevel error -y -i "$src" \
    -map 0 -map '-0:d?' -map_chapters 0 -map_metadata 0 \
    -c copy -c:v:"$vidx" libsvtav1 -preset "$PRESET" -crf "$CRF" -pix_fmt:v:"$vidx" yuv420p10le \
    -max_muxing_queue_size 4096 "${extra[@]}" \
    -progress "$STATE/progress.txt" -stats_period 30 \
    -f "$fmt" "$tmp" 2> "$WORK/ffmpeg.err"; then
    rm -f "$tmp"
    skip "$src" "$size" "encode failed: $(head -c 300 "$WORK/ffmpeg.err" | tr '\n\t' '  ')"
    alert "AV1 loop: encode failed" "$src stays as it is and is skipped from now on. See service.log."
    current="" current_key=""
    continue
  fi
  # ffmpeg carries on past a damaged spot in the original. Converting it
  # would only copy the damage, so leave it for a new download instead.
  # SVT-AV1 prints its own banner (Svt[info]) unless SVT_LOG keeps it quiet;
  # those lines are not errors.
  grep -v '^Svt\[' "$WORK/ffmpeg.err" > "$WORK/ffmpeg.err.new" || true
  mv -f "$WORK/ffmpeg.err.new" "$WORK/ffmpeg.err"
  if [[ -s $WORK/ffmpeg.err ]]; then
    rm -f "$tmp"
    skip "$src" "$size" "the original has read errors: $(head -c 300 "$WORK/ffmpeg.err" | tr '\n\t' '  ')"
    alert "AV1 loop: a movie has read errors" "$src stays as it is and is skipped from now on. It may be damaged; Radarr can fetch it again."
    current="" current_key=""
    continue
  fi
  mins=$((($(date +%s) - t0 + 30) / 60))

  status "checking: $src"
  why=$(verify "$src" "$tmp")
  new_size=$(stat -c %s "$tmp")
  if [[ -z $why ]] && (( new_size * 100 >= size * 95 )); then
    why="not smaller: $(mib "$size") MiB before, $(mib "$new_size") MiB after"
  fi
  if [[ -n $why ]]; then
    rm -f "$tmp"
    skip "$src" "$size" "$why"
    alert "AV1 loop: a movie failed its checks" "$src stays as it is and is skipped from now on: $why"
    current="" current_key=""
    continue
  fi

  # Radarr may have replaced the file while it was encoding.
  if [[ ! -f $src ]] || [[ $(stat -c %s "$src") != "$size" ]] || [[ $(stat -c %Y "$src") != "$mtime" ]]; then
    rm -f "$tmp"
    set_tries "$src" "$size" 0
    log "the original changed while encoding; dropped the new file and it will be looked at again"
    current="" current_key=""
    continue
  fi

  # Swap: one rename on the same file system. The original is deleted by
  # it, so this only happens after every check above has passed.
  # Keep the original's date where the file system allows it. Through the
  # bindfs view every file shows as rileyt's, and only the owner may set a
  # file's date, so there it is refused and the file keeps the date it was
  # converted. That stopped the first real run (Dec 8 2026, exit 1).
  touch -r "$src" "$tmp" 2> /dev/null || true
  printf '%s\n%s\n' "$src" "$tmp" > "$JOURNAL"
  sync "$tmp"
  mv -f "$tmp" "$src"
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -Is)" "$src" "$codec" "$(mib "$size")" "$(mib "$new_size")" "$mins" >> "$DONE"
  rm -f "$JOURNAL"
  set_tries "$src" "$size" 0
  current="" current_key=""
  converted=$((converted + 1))
  log "done in $mins min: $(mib "$size") -> $(mib "$new_size") MiB, original replaced"
done 4< "$list"

log "run finished: $converted converted this run, $(wc -l < "$DONE") in total"
if [[ $(cut -d' ' -f3- "$STATE/status.txt" 2>/dev/null) != paused* && $(cut -d' ' -f3- "$STATE/status.txt" 2>/dev/null) != waiting* ]]; then
  status "idle: $converted converted this run, $(wc -l < "$DONE") in total"
fi
