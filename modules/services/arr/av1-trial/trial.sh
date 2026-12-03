# AV1 trial: encodes one whole movie to AV1 on the CPU (SVT-AV1), times it,
# and measures size, quality (VMAF) and decode speed. The original movie is
# only read, never changed: the AV1 copy goes into its own folder.
#
# Settings come from the environment (set by av1-trial.nix):
#   LIBRARY      movie library to read from and write the trial folder into
#   STATE        directory for the report, progress and the "already ran" stamp
#   RUN_ID       bump it in Nix to run the trial again
#   MOVIE        a movie file, relative to LIBRARY; empty = pick one (below)
#   PRESET       SVT-AV1 preset
#   CRF          SVT-AV1 CRF (lower is bigger and better)
#   THREADS_VMAF threads for the VMAF pass
#   SVT_VERSION  SVT-AV1 version, for the report
#   MIN_SIZE     skip files smaller than this (find -size), so extras and
#                samples are never picked
#
# With MOVIE empty it picks the shortest 1080p SDR H.264 movie that runs at
# least an hour (then any 1080p SDR movie, then any movie of an hour or
# more), so the whole encode fits in an evening.
#
# Output: "<LIBRARY>/AV1 Trial - <movie>/AV1 Trial - <movie> - AV1.mkv", with
# all audio tracks, subtitles and chapters copied. Jellyfin shows it as its
# own item next to the original, so the two can be played back to back.

set -euo pipefail

: "${LIBRARY:?}" "${STATE:?}" "${RUN_ID:?}" "${PRESET:?}" "${CRF:?}" "${THREADS_VMAF:?}" "${SVT_VERSION:?}" "${MIN_SIZE:?}"
MOVIE=${MOVIE:-}

# Everything also goes to service.log, which the GitHub runner can read
# (it cannot read the journal).
exec > >(tee -a "$STATE/service.log") 2>&1

stamp="$STATE/done-$RUN_ID"
if [[ -e $stamp ]]; then
  echo "AV1 trial $RUN_ID already ran; the report is $STATE/report.txt"
  exit 0
fi

work="$STATE/work"
rm -rf "$work"
mkdir -p "$work"
report="$STATE/report-$RUN_ID.txt"
: > "$report"

say() { printf '%s\n' "$*" | tee -a "$report"; }
now() { date +%s.%N; }
since() { awk -v a="$1" -v b="$(now)" 'BEGIN {printf "%.0f", b - a}'; }
hms() { awk -v s="$1" 'BEGIN {printf "%dh %02dm", s / 3600, (s % 3600) / 60}'; }

# Bytes of the first video stream, from its packets (reads the whole file).
video_bytes() {
  ffprobe -v error -select_streams v:0 -show_entries packet=size -of csv=p=0 "$1" |
    awk -F, '{s += $1} END {printf "%d\n", s}'
}

say "AV1 trial $RUN_ID, started $(date -Is)"
say "Settings: SVT-AV1 $SVT_VERSION, preset $PRESET, CRF $CRF, 10-bit; audio, subtitles and chapters copied"
say "CPU: $(awk -F': ' '/model name/ {print $2; exit}' /proc/cpuinfo), $(nproc) threads"
say ""

# 1. Choose the movie.
if [[ -n $MOVIE ]]; then
  src="$LIBRARY/$MOVIE"
  if [[ ! -f $src ]]; then
    say "The movie set in Nix was not found: $src"
    exit 1
  fi
else
  # path, codec, width, transfer, duration (s), bytes
  list="$work/movies.tsv"
  : > "$list"
  while IFS= read -r -u 3 -d '' f; do
    info=$(ffprobe -v error -select_streams v:0 \
      -show_entries stream=codec_name,width,color_transfer:format=duration \
      -of json "$f" 2>/dev/null) || continue
    row=$(jq -r '[.streams[0].codec_name // "?", .streams[0].width // 0,
                  .streams[0].color_transfer // "unknown",
                  (.format.duration // "0" | tonumber | floor)] | @tsv' <<< "$info") || continue
    printf '%s\t%s\t%s\n' "$f" "$row" "$(stat -c %s "$f")" >> "$list"
  done 3< <(find "$LIBRARY" -type f \( -iname '*.mkv' -o -iname '*.mp4' -o -iname '*.m4v' \) \
    -size +"$MIN_SIZE" -not -path '*/AV1 Trial - */*' -print0)

  say "Movies found: $(wc -l < "$list") (larger than $MIN_SIZE)"
  awk -F'\t' '{c[$2]++} END {for (k in c) printf "  %s: %d\n", k, c[k]}' "$list" | tee -a "$report"

  # Shortest first among those that run at least an hour. The single quotes
  # are on purpose: these are awk conditions.
  # shellcheck disable=SC2016
  sdr1080='$3 >= 1700 && $3 < 3000 && $4 != "smpte2084" && $4 != "arib-std-b67" && $5 >= 3600'
  # shellcheck disable=SC2016
  hour='$5 >= 3600'
  src=""
  for cond in "$sdr1080 && \$2 == \"h264\"" "$sdr1080" "$hour" '1'; do
    src=$(awk -F'\t' "$cond" "$list" | sort -t$'\t' -k5,5n | head -n1 | cut -f1)
    if [[ -n $src ]]; then break; fi
  done
  if [[ -z $src ]]; then
    say "No movie to test. Is the game drive mounted and is $LIBRARY the movie folder?"
    exit 1
  fi
fi

# Radarr keeps each movie in a "Title (Year)" folder; use that name, or the
# file name for a movie that sits loose in the library.
if [[ $(dirname "$src") == "$LIBRARY" ]]; then
  name=$(basename "$src")
  name=${name%.*}
else
  name=$(basename "$(dirname "$src")")
fi

info=$(ffprobe -v error -select_streams v:0 \
  -show_entries stream=codec_name,width,height,color_transfer,avg_frame_rate:format=duration \
  -of json "$src")
codec=$(jq -r '.streams[0].codec_name' <<< "$info")
width=$(jq -r '.streams[0].width' <<< "$info")
height=$(jq -r '.streams[0].height' <<< "$info")
transfer=$(jq -r '.streams[0].color_transfer // "unknown"' <<< "$info")
duration=$(jq -r '.format.duration | tonumber | floor' <<< "$info")
side=$(ffprobe -v error -select_streams v:0 -show_entries stream_side_data=side_data_type -of csv=p=0 "$src" || true)
dovi=no
if [[ ${side,,} == *dovi* ]]; then dovi=yes; fi
src_bytes=$(stat -c %s "$src")

say ""
say "Movie: $name"
say "Source: $codec ${width}x${height}, transfer $transfer, Dolby Vision $dovi, $(hms "$duration") long, $((src_bytes / 1048576)) MiB"

dir="$LIBRARY/AV1 Trial - $name"
out="$dir/AV1 Trial - $name - AV1.mkv"
mkdir -p "$dir"
partial="$dir/.encoding.mkv"

# MP4 text subtitles cannot be copied into MKV, so only MKV keeps subtitles
# and attachments (fonts for styled subtitles).
extra=()
if [[ ${src,,} == *.mkv ]]; then extra=(-map '0:s?' -map '0:t?'); fi

# 2. Encode. Progress goes to progress.txt (out_time, speed) for the report
# workflow. The file is renamed into place only when the encode finished, so
# Jellyfin never sees half a movie.
say ""
say "Encoding started $(date -Is)"
t0=$(now)
ffmpeg -nostdin -hide_banner -loglevel warning -y -i "$src" \
  -map 0:v:0 -map '0:a?' "${extra[@]}" -map_chapters 0 \
  -c copy -c:v libsvtav1 -preset "$PRESET" -crf "$CRF" -pix_fmt yuv420p10le \
  -progress "$STATE/progress.txt" -stats_period 30 \
  -f matroska "$partial"
enc_s=$(since "$t0")
mv -f "$partial" "$out"
say "Encoding finished $(date -Is): took $(hms "$enc_s")"

frames=$(ffprobe -v error -select_streams v:0 -count_packets \
  -show_entries stream=nb_read_packets -of default=nw=1:nk=1 "$out")
enc_fps=$(awk -v f="$frames" -v s="$enc_s" 'BEGIN {printf "%.1f", f / s}')
rt=$(awk -v d="$duration" -v s="$enc_s" 'BEGIN {printf "%.2f", d / s}')
say "Speed: $enc_fps frames per second, ${rt}x real time ($frames frames)"

# 3. Size.
out_bytes=$(stat -c %s "$out")
sv=$(video_bytes "$src")
av=$(video_bytes "$out")
pct() { awk -v o="$1" -v a="$2" 'BEGIN {p = (1 - a / o) * 100; if (p >= 0) printf "%.1f%% smaller", p; else printf "%.1f%% bigger", -p}'; }
say "File: $((src_bytes / 1048576)) MiB -> $((out_bytes / 1048576)) MiB ($(pct "$src_bytes" "$out_bytes"))"
say "Video only: $((sv / 1048576)) MiB -> $((av / 1048576)) MiB ($(pct "$sv" "$av")), $(awk -v b="$av" -v d="$duration" 'BEGIN {printf "%.1f", b * 8 / d / 1000000}') Mbit/s"

# 4. Decode speed with dav1d on 2 threads over the first 2 minutes, a
# stand-in for a weak player. Real time is the movie's frame rate.
fr=$(jq -r '.streams[0].avg_frame_rate' <<< "$info")
t0=$(now)
ffmpeg -nostdin -hide_banner -loglevel error -threads 2 -c:v libdav1d -t 120 -i "$out" -map 0:v:0 -f null -
dec=$(awk -v s="$(since "$t0")" -v fr="$fr" 'BEGIN {split(fr, a, "/"); f = a[1] / a[2]; printf "%.0f", f * 120 / (s > 0 ? s : 1)}')
say "dav1d decode on 2 threads: about $dec frames per second (the movie needs $(awk -v fr="$fr" 'BEGIN {split(fr, a, "/"); printf "%.2f", a[1] / a[2]}'))"

# 5. HDR.
if [[ $transfer == smpte2084 || $transfer == arib-std-b67 ]]; then
  t=$(ffprobe -v error -select_streams v:0 -show_entries stream=color_transfer -of default=nw=1:nk=1 "$out")
  fsd=$(ffprobe -v error -select_streams v:0 -read_intervals '%+#1' -show_frames \
    -show_entries frame_side_data=side_data_type -of csv=p=0 "$out" || true)
  md=no
  if [[ ${fsd,,} == *mastering* ]]; then md=yes; fi
  say "HDR: transfer $t, mastering metadata kept: $md"
  if [[ $dovi == yes ]]; then say "Dolby Vision was dropped; AV1 keeps the HDR10 base only."; fi
fi

say ""
say "The AV1 copy is ready to play: $out"
say "Measuring quality (VMAF, every 5th frame) $(date -Is) ..."
cp "$report" "$STATE/report.txt"

# 6. Quality. Every 5th frame keeps this well under the encode time.
vmaf_model=vmaf_v0.6.1
if (( width >= 3000 )); then vmaf_model=vmaf_4k_v0.6.1; fi
vlog="$work/vmaf.json"
t0=$(now)
ffmpeg -nostdin -hide_banner -loglevel error -i "$out" -i "$src" -lavfi \
  "[0:v]setpts=PTS-STARTPTS,format=yuv420p10le[d];[1:v]setpts=PTS-STARTPTS,format=yuv420p10le[r];[d][r]libvmaf=model=version=$vmaf_model:n_threads=$THREADS_VMAF:n_subsample=5:log_fmt=json:log_path=$vlog" \
  -f null -
vmaf_mean=$(jq -r '.pooled_metrics.vmaf.mean | . * 100 | round / 100' "$vlog")
vmaf_low=$(jq -r '[.frames[].metrics.vmaf] | sort | .[(length / 100 | floor)] | . * 100 | round / 100' "$vlog")
say "VMAF: mean $vmaf_mean, worst 1% $vmaf_low (took $(hms "$(since "$t0")"))"

jq -n --arg movie "$name" --arg codec "$codec" --argjson width "$width" --argjson height "$height" \
  --arg transfer "$transfer" --arg dovi "$dovi" --argjson duration_s "$duration" \
  --argjson preset "$PRESET" --argjson crf "$CRF" --argjson encode_s "$enc_s" \
  --argjson encode_fps "$enc_fps" --argjson src_bytes "$src_bytes" --argjson av1_bytes "$out_bytes" \
  --argjson src_video_bytes "$sv" --argjson av1_video_bytes "$av" --argjson dav1d_2t_fps "$dec" \
  --argjson vmaf_mean "$vmaf_mean" --argjson vmaf_worst_1pct "$vmaf_low" \
  '$ARGS.named' > "$STATE/report.json"

say ""
say "Finished $(date -Is)."
cp "$report" "$STATE/report.txt"
rm -rf "$work"
touch "$stamp"
