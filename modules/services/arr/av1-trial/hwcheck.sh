# QuickSync check for the AV1 trial: can Jellyfin use the Intel iGPU to
# decode AV1 and to convert it for a device that cannot play AV1?
#
# It runs as the jellyfin user with Jellyfin's own environment and Jellyfin's
# own ffmpeg, so it sees exactly what Jellyfin sees. Two parts:
#
#   A. Once per run id: the iGPU on the PCI bus and its kernel driver, the
#      render node and whether jellyfin may open it, what the Intel media
#      driver says it can do (vainfo), Jellyfin's saved hardware settings,
#      and real decode and transcode tests on short 10-bit AV1 test clips.
#      Once the trial's AV1 movie exists, also a QuickSync decode of its
#      first minute.
#   B. Every run: the newest Jellyfin ffmpeg logs (a transcode, a remux or
#      nothing at all tells how a device was served) and the newest reasons
#      Jellyfin gave for transcoding.
#
# Settings come from the environment (set by av1-trial.nix):
#   OUT        directory for qsv-check.txt
#   RUN_ID     the trial's run id
#   RENDER     the Intel render node Jellyfin is set to use
#   PCI        the iGPU's PCI address
#   FF         Jellyfin's ffmpeg
#   ENCODING   Jellyfin's encoding.xml
#   JF_LOGDIR  Jellyfin's log directory
#   LIBRARY    the movie library, to find the trial's AV1 movie

set -euo pipefail

: "${OUT:?}" "${RUN_ID:?}" "${RENDER:?}" "${PCI:?}" "${FF:?}" "${ENCODING:?}" "${JF_LOGDIR:?}" "${LIBRARY:?}"

work="$OUT/work"
mkdir -p "$work"
hw="$OUT/hw-$RUN_ID.txt"
real="$OUT/real-$RUN_ID.txt"
next="$OUT/qsv-check.txt.new"

now() { date +%s.%N; }

# run_test <name> <frames> <ffmpeg args...>: runs Jellyfin's ffmpeg, reports
# OK with frames per second, or FAILED with the error. A VA-API decode that
# quietly falls back to the CPU counts as FAILED.
run_test() {
  local name=$1 frames=$2 t0 s err
  shift 2
  t0=$(now)
  if "$FF" -nostdin -hide_banner -loglevel warning "$@" > "$work/log" 2>&1 &&
    ! grep -qiE 'failed setup|hwaccel initiali[sz]ation returned error|falling back' "$work/log"; then
    s=$(awk -v a="$t0" -v b="$(now)" 'BEGIN {printf "%.2f", b - a}')
    printf '  %-44s OK, %s fps\n' "$name" "$(awk -v f="$frames" -v s="$s" 'BEGIN {printf "%.0f", f / s}')"
  else
    err=$(grep -iE 'error|fail|not|unsupported|invalid' "$work/log" | tail -n 3 | tr '\n' ' ' | cut -c1-300)
    printf '  %-44s FAILED: %s\n' "$name" "${err:-see service log}"
  fi
}

if [[ ! -e $hw ]]; then
  {
    echo "== Hardware (checked $(date -Is), as user $(id -un), groups $(id -Gn))"
    dev="/sys/bus/pci/devices/$PCI"
    if [[ -e $dev ]]; then
      drv=none
      if [[ -e $dev/driver ]]; then drv=$(basename "$(readlink -f "$dev/driver")"); fi
      vendor=$(cat "$dev/vendor")
      echo "iGPU at $PCI: vendor $vendor, device $(cat "$dev/device"), kernel driver $drv"
      if [[ $vendor != 0x8086 ]]; then echo "  That is not an Intel device."; fi
      if [[ $drv != i915 && $drv != xe ]]; then echo "  Intel graphics need the i915 or xe kernel driver."; fi
    else
      echo "iGPU at $PCI: NOT FOUND. It may be switched off in the BIOS while the NVIDIA cards are in."
    fi
    echo "Render nodes:"
    find /dev/dri/by-path/ -mindepth 1 -printf '  %f -> %l\n' 2>&1 || echo "  /dev/dri/by-path is missing"
    if [[ -r $RENDER && -w $RENDER ]]; then
      echo "Jellyfin can open $RENDER: yes"
    else
      echo "Jellyfin can open $RENDER: NO (missing, or not in the render group)"
    fi
    echo
    echo "== Intel media driver (vainfo)"
    vainfo --display drm --device "$RENDER" > "$work/vainfo" 2>&1 || true
    grep -iE 'driver version|vainfo: va-api version' "$work/vainfo" | sed 's/^/  /' || true
    echo "  AV1, HEVC and H.264 abilities (VLD = decode, Enc* = encode):"
    grep -E 'VAProfile(AV1|HEVC|H264)' "$work/vainfo" | sed 's/^ */    /' || echo "    none listed"
    if ! grep -q 'VAProfile' "$work/vainfo"; then
      echo "  vainfo output:"
      tail -n 8 "$work/vainfo" | sed 's/^/    /'
    fi
    echo
    echo "== Jellyfin hardware settings (encoding.xml)"
    if [[ -r $ENCODING ]]; then
      for tag in HardwareAccelerationType QsvDevice VaapiDevice EnableHardwareEncoding \
        EnableDecodingColorDepth10Hevc EnableDecodingColorDepth10Vp9 \
        EnableIntelLowPowerH264HwEncoder EnableIntelLowPowerHevcHwEncoder \
        AllowHevcEncoding AllowAv1Encoding EnableTonemapping EnableVppTonemapping; do
        v=$(sed -n "s:.*<$tag>\(.*\)</$tag>.*:\1:p" "$ENCODING" | head -n1)
        printf '  %-36s %s\n' "$tag" "${v:-(not set, Jellyfin default)}"
      done
      printf '  %-36s %s\n' HardwareDecodingCodecs \
        "$(tr -d '\n' < "$ENCODING" | sed -n 's:.*<HardwareDecodingCodecs>\(.*\)</HardwareDecodingCodecs>.*:\1:p' |
          grep -o '<string>[^<]*' | sed 's/<string>//' | tr '\n' ' ')"
    else
      echo "  cannot read $ENCODING"
    fi
    echo
    echo "== Tests with Jellyfin's ffmpeg ($("$FF" -version | head -n1 | cut -d' ' -f1-3))"
    # 10-bit AV1 test clips, made on the CPU: 1080p for 10 s, 4K for 5 s.
    "$FF" -nostdin -hide_banner -loglevel error -y -f lavfi -i testsrc2=s=1920x1080:r=24:d=10 \
      -c:v libsvtav1 -preset 10 -crf 30 -pix_fmt yuv420p10le "$work/av1-1080p.mkv" 2> "$work/clip.log" ||
      echo "  could not make the 1080p test clip"
    "$FF" -nostdin -hide_banner -loglevel error -y -f lavfi -i testsrc2=s=3840x2160:r=24:d=5 \
      -c:v libsvtav1 -preset 10 -crf 30 -pix_fmt yuv420p10le "$work/av1-2160p.mkv" 2> "$work/clip.log" ||
      echo "  could not make the 4K test clip"
    va=(-init_hw_device "vaapi=va:$RENDER,driver=iHD")
    qsv=(-init_hw_device "vaapi=va:$RENDER,driver=iHD" -init_hw_device qsv=qs@va -filter_hw_device qs
      -hwaccel qsv -hwaccel_output_format qsv)
    run_test "AV1 1080p 10-bit decode, VA-API" 240 "${va[@]}" -hwaccel vaapi -hwaccel_device va \
      -hwaccel_output_format vaapi -i "$work/av1-1080p.mkv" -f null -
    run_test "AV1 1080p 10-bit decode, QuickSync" 240 "${qsv[@]}" -c:v av1_qsv \
      -i "$work/av1-1080p.mkv" -f null -
    run_test "AV1 4K 10-bit decode, QuickSync" 120 "${qsv[@]}" -c:v av1_qsv \
      -i "$work/av1-2160p.mkv" -f null -
    run_test "AV1 1080p -> H.264 8 Mbit/s, QuickSync" 240 "${qsv[@]}" -c:v av1_qsv \
      -i "$work/av1-1080p.mkv" -vf 'vpp_qsv=format=nv12' -c:v h264_qsv -b:v 8M -f null -
    run_test "AV1 1080p -> HEVC 8 Mbit/s, QuickSync" 240 "${qsv[@]}" -c:v av1_qsv \
      -i "$work/av1-1080p.mkv" -c:v hevc_qsv -b:v 8M -f null -
    run_test "AV1 1080p decode on the CPU (dav1d)" 240 -c:v libdav1d \
      -i "$work/av1-1080p.mkv" -f null -
    echo "  (24 fps is real time; a transcode needs well above it to keep up.)"
  } > "$hw.new" 2>&1
  mv -f "$hw.new" "$hw"
fi

# The trial's AV1 movie, once it is ready: QuickSync decode of the first minute.
movie=$(find "$LIBRARY" -maxdepth 2 -path '*/AV1 Trial - */*' -name '* - AV1.mkv' -print -quit 2> /dev/null || true)
if [[ -n $movie && ! -e $real ]]; then
  {
    echo "== The trial movie, first minute (checked $(date -Is))"
    fr=$("$(dirname "$FF")/ffprobe" -v error -select_streams v:0 -show_entries stream=avg_frame_rate \
      -of default=nw=1:nk=1 "$movie" || echo 24/1)
    frames=$(awk -v fr="$fr" 'BEGIN {split(fr, a, "/"); f = (a[2] > 0 ? a[1] / a[2] : 24); printf "%.0f", f * 60}')
    run_test "QuickSync decode" "$frames" -init_hw_device "vaapi=va:$RENDER,driver=iHD" \
      -init_hw_device qsv=qs@va -hwaccel qsv -hwaccel_output_format qsv -c:v av1_qsv \
      -t 60 -i "$movie" -map 0:v:0 -f null -
    run_test "QuickSync transcode to H.264 8 Mbit/s" "$frames" -init_hw_device "vaapi=va:$RENDER,driver=iHD" \
      -init_hw_device qsv=qs@va -hwaccel qsv -hwaccel_output_format qsv -c:v av1_qsv \
      -t 60 -i "$movie" -map 0:v:0 -vf 'vpp_qsv=format=nv12' -c:v h264_qsv -b:v 8M -f null -
  } > "$real.new" 2>&1
  mv -f "$real.new" "$real"
fi

{
  echo "QuickSync check for AV1 trial $RUN_ID, updated $(date -Is)"
  echo
  cat "$hw"
  if [[ -e $real ]]; then
    echo
    cat "$real"
  fi
  echo
  echo "== How Jellyfin served the latest plays (newest first)"
  echo "   Transcode = Jellyfin converted the video; Remux or DirectStream = it only"
  echo "   repackaged it; no new log while a device plays = direct play."
  mapfile -t logs < <(find "$JF_LOGDIR" -maxdepth 1 -name 'FFmpeg.*.log' -printf '%T@ %p\n' 2> /dev/null |
    sort -rn | head -n 6 | cut -d' ' -f2-)
  if (( ${#logs[@]} == 0 )); then echo "  none yet"; fi
  for l in "${logs[@]}"; do
    echo "-- $(basename "$l") ($(date -r "$l" '+%F %T'))"
    # The command line Jellyfin ran: input, decoder and encoder.
    grep -m1 -oE '(-hwaccel [a-z]+|-c:v [a-z0-9_]+|-codec:v:0 [a-z0-9_]+).*' "$l" | cut -c1-400 | sed 's/^/   /' || true
    grep -m1 -oE 'Input #0.*' "$l" | cut -c1-200 | sed 's/^/   /' || true
    grep -iE 'error|failed' "$l" | head -n 3 | cut -c1-200 | sed 's/^/   /' || true
    tr '\r' '\n' < "$l" | grep 'speed=' | tail -n1 | sed 's/^/   last: /' || true
  done
  echo
  echo "== Newest transcode reasons in Jellyfin's log"
  main=$(find "$JF_LOGDIR" -maxdepth 1 -name '*.log' -not -name 'FFmpeg.*' -printf '%T@ %p\n' 2> /dev/null |
    sort -rn | head -n1 | cut -d' ' -f2-)
  if [[ -n $main ]]; then
    grep -oE 'TranscodeReasons=[A-Za-z0-9%,]+' "$main" | sed 's/%2C/, /g' | tail -n 5 | sed 's/^/  /' || true
  fi
} > "$next" 2>&1
mv -f "$next" "$OUT/qsv-check.txt"
