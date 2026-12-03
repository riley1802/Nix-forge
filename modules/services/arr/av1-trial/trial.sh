# AV1 trial: cuts short clips from a few movies, encodes them to AV1 on the
# CPU (SVT-AV1), and measures size, quality (VMAF), encode speed and decode
# speed. The original movie files are only read, never changed.
#
# Settings come from the environment (set by av1-trial.nix):
#   LIBRARY      movie library to read from and write the trial folders into
#   STATE        directory for the report and the "already ran" stamp
#   RUN_ID       bump it in Nix to run the trial again
#   CLIP_SECONDS length of each clip
#   PRESET       SVT-AV1 preset
#   CRFS         space-separated CRF values; one AV1 file per value
#   MOVIES       how many movies to pick
#   THREADS_VMAF threads for the VMAF pass
#   SVT_VERSION  SVT-AV1 version, for the report
#   MIN_SIZE     skip files smaller than this (find -size, e.g. 300M), so
#                extras and samples are not picked
#
# For each movie it writes one folder into the library:
#   "AV1 Trial - <movie>/AV1 Trial - <movie> - original.mkv"  (stream copy)
#   "AV1 Trial - <movie>/AV1 Trial - <movie> - AV1 crf<N>.mkv"
# Jellyfin shows the files of one folder as versions of one item, so the
# original clip and the AV1 clips can be played back to back on each device.
# Subtitle tracks are kept (from MKV sources), so the playback test can show
# what turning them on does: image subtitles (PGS) make Jellyfin transcode.

set -euo pipefail

: "${LIBRARY:?}" "${STATE:?}" "${RUN_ID:?}" "${CLIP_SECONDS:?}" "${PRESET:?}" "${CRFS:?}" "${MOVIES:?}" "${THREADS_VMAF:?}" "${SVT_VERSION:?}" "${MIN_SIZE:?}"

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
json="$STATE/report-$RUN_ID.json"
: > "$report"
echo '[]' > "$json"

say() { printf '%s\n' "$*" | tee -a "$report"; }

# Seconds since the epoch, with fractions.
now() { date +%s.%N; }

# Bytes of the first video stream, from its packets.
video_bytes() {
  ffprobe -v error -select_streams v:0 -show_entries packet=size -of csv=p=0 "$1" |
    awk -F, '{s += $1} END {printf "%d\n", s}'
}

frames() {
  ffprobe -v error -select_streams v:0 -count_packets \
    -show_entries stream=nb_read_packets -of csv=p=0 "$1"
}

say "AV1 trial $RUN_ID, started $(date -Is)"
say "Settings: SVT-AV1 preset $PRESET, CRF $CRFS, 10-bit, ${CLIP_SECONDS} s clips, audio and subtitles copied"
say "Tools: $(ffmpeg -hide_banner -version | head -n1)"
say "SVT-AV1: $SVT_VERSION"
say "CPU: $(awk -F': ' '/model name/ {print $2; exit}' /proc/cpuinfo), $(nproc) threads"
say ""

# 1. List the movies: path, codec, width, height, transfer, duration, bytes.
list="$work/movies.tsv"
: > "$list"
while IFS= read -r -u 3 -d '' f; do
  info=$(ffprobe -v error -select_streams v:0 \
    -show_entries stream=codec_name,width,height,color_transfer:format=duration \
    -of json "$f" 2>/dev/null) || continue
  row=$(jq -r '[.streams[0].codec_name // "?", .streams[0].width // 0, .streams[0].height // 0,
                .streams[0].color_transfer // "unknown", (.format.duration // "0" | tonumber | floor)] | @tsv' \
    <<< "$info") || continue
  printf '%s\t%s\t%s\n' "$f" "$row" "$(stat -c %s "$f")" >> "$list"
done 3< <(find "$LIBRARY" -type f \( -iname '*.mkv' -o -iname '*.mp4' -o -iname '*.m4v' \) \
  -size +"$MIN_SIZE" -not -path '*/AV1 Trial - */*' -print0)

total=$(wc -l < "$list")
say "Movies found: $total (larger than $MIN_SIZE, under $LIBRARY)"
if (( total == 0 )); then
  say "Nothing to test. Is the game drive mounted and is $LIBRARY the movie folder?"
  exit 1
fi
awk -F'\t' '{c[$2]++} END {for (k in c) printf "  %s: %d\n", k, c[k]}' "$list" | tee -a "$report"
awk -F'\t' '{if ($3 >= 3000) r="2160p"; else if ($3 >= 1700) r="1080p"; else r="below 1080p"; c[r]++}
  END {for (k in c) printf "  %s: %d\n", k, c[k]}' "$list" | tee -a "$report"
awk -F'\t' '$5 == "smpte2084" || $5 == "arib-std-b67" {n++} END {printf "  HDR: %d\n", n}' "$list" | tee -a "$report"
say ""

# 2. Pick the movies: the biggest 4K one, the biggest 1080p H.264 one, the
# biggest 1080p HEVC one, then the biggest of the rest until MOVIES are picked.
picked="$work/picked.txt"
: > "$picked"
pick() { # pick <awk condition>
  local p
  p=$(awk -F'\t' "$1" "$list" | sort -t$'\t' -k7,7nr | grep -vxFf "$picked" | head -n1 || true)
  if [[ -n $p ]] && (( $(wc -l < "$picked") < MOVIES )); then
    printf '%s\n' "$p" >> "$picked"
  fi
}
# The single quotes are on purpose: these are awk conditions.
# shellcheck disable=SC2016
{
  pick '$3 >= 3000'
  pick '$3 >= 1700 && $3 < 3000 && $2 == "h264"'
  pick '$3 >= 1700 && $3 < 3000 && $2 == "hevc"'
}
while (( $(wc -l < "$picked") < MOVIES )) && (( $(wc -l < "$picked") < total )); do
  before=$(wc -l < "$picked")
  pick '1'
  if (( $(wc -l < "$picked") == before )); then break; fi
done

# 3. Cut, encode and measure each movie.
while IFS=$'\t' read -r -u 3 src codec width height transfer duration bytes; do
  # Radarr keeps each movie in a "Title (Year)" folder; use that name, or the
  # file name for a movie that sits loose in the library.
  if [[ $(dirname "$src") == "$LIBRARY" ]]; then
    name=$(basename "$src")
    name=${name%.*}
  else
    name=$(basename "$(dirname "$src")")
  fi
  dir="$LIBRARY/AV1 Trial - $name"
  base="$dir/AV1 Trial - $name"
  mkdir -p "$dir"
  start=$(( duration * 3 / 10 ))
  hdr=no
  if [[ $transfer == smpte2084 || $transfer == arib-std-b67 ]]; then hdr=yes; fi
  dovi=no
  side=$(ffprobe -v error -select_streams v:0 -show_entries stream_side_data=side_data_type -of csv=p=0 "$src" || true)
  if [[ ${side,,} == *dovi* ]]; then dovi=yes; fi

  say "== $name"
  say "Source: $codec ${width}x${height}, HDR $hdr, Dolby Vision $dovi, $((bytes / 1048576)) MiB, $((duration / 60)) min; clip from minute $((start / 60))"

  # MP4 text subtitles cannot be copied into MKV, so only MKV keeps them.
  subs=()
  if [[ ${src,,} == *.mkv ]]; then subs=(-map '0:s?'); fi
  orig="$base - original.mkv"
  ffmpeg -nostdin -hide_banner -loglevel error -y -ss "$start" -t "$CLIP_SECONDS" -i "$src" \
    -map 0:v:0 -map '0:a?' "${subs[@]}" -c copy -map_chapters -1 -avoid_negative_ts make_zero "$orig"
  ob=$(video_bytes "$orig")
  of=$(frames "$orig")
  say "Original clip: video $((ob / 1048576)) MiB, $of frames"

  vmaf_model=vmaf_v0.6.1
  if (( width >= 3000 )); then vmaf_model=vmaf_4k_v0.6.1; fi

  for crf in $CRFS; do
    out="$base - AV1 crf$crf.mkv"
    t0=$(now)
    ffmpeg -nostdin -hide_banner -loglevel error -y -i "$orig" -map 0:v:0 -map '0:a?' -map '0:s?' \
      -c:a copy -c:s copy -c:v libsvtav1 -preset "$PRESET" -crf "$crf" -pix_fmt yuv420p10le "$out"
    t1=$(now)
    ab=$(video_bytes "$out")
    enc_s=$(awk -v a="$t0" -v b="$t1" 'BEGIN {printf "%.1f", b - a}')
    enc_fps=$(awk -v f="$of" -v s="$enc_s" 'BEGIN {printf "%.1f", f / s}')
    smaller=$(awk -v o="$ob" -v a="$ab" 'BEGIN {printf "%.1f", (1 - a / o) * 100}')
    change=$(awk -v p="$smaller" 'BEGIN {if (p >= 0) printf "%.1f%% smaller", p; else printf "%.1f%% bigger", -p}')
    movie_h=$(awk -v d="$duration" -v f="$of" -v c="$CLIP_SECONDS" -v fps="$enc_fps" \
      'BEGIN {printf "%.1f", d * (f / c) / fps / 3600}')

    vlog="$work/vmaf-$crf.json"
    ffmpeg -nostdin -hide_banner -loglevel error -i "$out" -i "$orig" -lavfi \
      "[0:v]setpts=PTS-STARTPTS,format=yuv420p10le[d];[1:v]setpts=PTS-STARTPTS,format=yuv420p10le[r];[d][r]libvmaf=model=version=$vmaf_model:n_threads=$THREADS_VMAF:n_subsample=2:log_fmt=json:log_path=$vlog" \
      -f null -
    vmaf_mean=$(jq -r '.pooled_metrics.vmaf.mean | . * 100 | round / 100' "$vlog")
    vmaf_low=$(jq -r '[.frames[].metrics.vmaf] | sort | .[(length / 100 | floor)] | . * 100 | round / 100' "$vlog")

    # Decode speed with dav1d on 2 threads, a stand-in for a weak player.
    # Real time is the source frame rate (24 fps for most films).
    t0=$(now)
    ffmpeg -nostdin -hide_banner -loglevel error -threads 2 -c:v libdav1d -i "$out" -map 0:v:0 -f null -
    t1=$(now)
    dec=$(awk -v f="$of" -v a="$t0" -v b="$t1" 'BEGIN {printf "%.0f", f / (b - a)}')

    hdr_kept=n/a
    if [[ $hdr == yes ]]; then
      t=$(ffprobe -v error -select_streams v:0 -show_entries stream=color_transfer -of default=nw=1:nk=1 "$out")
      fsd=$(ffprobe -v error -select_streams v:0 -read_intervals '%+#1' -show_frames \
        -show_entries frame_side_data=side_data_type -of csv=p=0 "$out" || true)
      md=no
      if [[ ${fsd,,} == *mastering* ]]; then md=yes; fi
      hdr_kept="transfer $t, mastering metadata $md"
      if [[ $dovi == yes ]]; then hdr_kept="$hdr_kept, Dolby Vision dropped (AV1 keeps the HDR10 base only)"; fi
    fi

    say "AV1 CRF $crf: video $((ab / 1048576)) MiB ($change than the original), VMAF mean $vmaf_mean, worst 1% $vmaf_low"
    say "  encode ${enc_s} s = $enc_fps fps, whole movie about $movie_h h; dav1d 2-thread decode $dec fps; HDR: $hdr_kept"

    jq --arg movie "$name" --arg codec "$codec" --argjson width "$width" --argjson height "$height" \
      --arg hdr "$hdr" --arg dovi "$dovi" --argjson crf "$crf" --argjson orig_bytes "$ob" \
      --argjson av1_bytes "$ab" --argjson percent_smaller "$smaller" --argjson enc_s "$enc_s" --argjson enc_fps "$enc_fps" \
      --argjson vmaf_mean "$vmaf_mean" --argjson vmaf_low "$vmaf_low" --argjson decode_fps "$dec" \
      --arg hdr_kept "$hdr_kept" --argjson movie_hours "$movie_h" \
      '. + [$ARGS.named]' "$json" > "$json.new"
    mv "$json.new" "$json"
  done
  say ""
done 3< "$picked"

say "Finished $(date -Is). Trial folders are under $LIBRARY, named \"AV1 Trial - ...\"."
cp "$report" "$STATE/report.txt"
cp "$json" "$STATE/report.json"
rm -rf "$work"
touch "$stamp"
