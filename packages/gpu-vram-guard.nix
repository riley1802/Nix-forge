{
  writeShellApplication,
  coreutils,
  gawk,
}:

# Runs a GPU program on one chosen card and stops it before it can starve that
# card of VRAM. Used by services/nemotron-speech and services/fluid-speech.
#
#   gpu-vram-guard --smi PATH --gpu PCI_BUS_ID_OR_UUID --expect NAME_PART \
#     --cap MIB --reserve MIB --floor MIB --label NAME -- COMMAND [ARGS...]
#
#   1. Finds the card by PCI bus id or GPU UUID (as nvidia-smi prints them)
#      and checks its name contains NAME_PART.
#   2. Refuses to start unless cap + reserve MiB is free on it.
#   3. Runs COMMAND with CUDA_VISIBLE_DEVICES set to that card only.
#   4. Every 2 seconds: kills COMMAND if it uses more than cap MiB, or if
#      free VRAM on the card drops under floor MiB. The per-process figure
#      comes from nvidia-smi's compute-apps list, matched on COMMAND's own pid,
#      so COMMAND must be the GPU program itself (not a wrapper script). It
#      appears a moment after the program makes its CUDA context; the guard
#      logs "watching the cap" when it first sees it, and warns only if there
#      is still none after 60 s.
# ggml has no hard VRAM limit on GeForce cards, so the cap is enforced by
# watching, not by the driver. A refusal or a kill exits 75, which the
# services list in RestartPreventExitStatus: the unit stays failed and the
# deploy report shows it. nvidia-smi comes in as --smi because it belongs
# to the driver package in config.hardware.nvidia.package.
writeShellApplication {
  name = "gpu-vram-guard";
  runtimeInputs = [
    coreutils
    gawk
  ];
  text = ''
    guard_exit=75
    smi="" gpu="" expect="" cap="" reserve="" floor="" label="gpu-vram-guard"
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --smi) smi="$2"; shift 2 ;;
        --gpu) gpu="$2"; shift 2 ;;
        --expect) expect="$2"; shift 2 ;;
        --cap) cap="$2"; shift 2 ;;
        --reserve) reserve="$2"; shift 2 ;;
        --floor) floor="$2"; shift 2 ;;
        --label) label="$2"; shift 2 ;;
        --) shift; break ;;
        *) echo "gpu-vram-guard: unknown argument $1" >&2; exit 2 ;;
      esac
    done
    for v in smi gpu expect cap reserve floor; do
      if [[ -z "''${!v}" ]]; then
        echo "gpu-vram-guard: --$v is required" >&2
        exit 2
      fi
    done
    if [[ $# -eq 0 ]]; then
      echo "gpu-vram-guard: no command after --" >&2
      exit 2
    fi

    # The NVIDIA nodes show up when the module loads; systemd does not
    # track them as devices (same wait as services/spark).
    for _ in $(seq 30); do
      [[ -e /dev/nvidia0 && -e /dev/nvidiactl ]] && break
      sleep 1
    done

    line="$("$smi" --query-gpu=pci.bus_id,uuid,name,memory.free \
      --format=csv,noheader,nounits | awk -F', ' -v id="$gpu" '$1 == id || $2 == id' || true)"
    if [[ -z "$line" ]]; then
      echo "$label: no GPU $gpu" >&2
      exit 1
    fi
    IFS=',' read -r _ uuid name free <<< "$line"
    uuid="''${uuid# }"
    name="''${name# }"
    free="''${free# }"
    if [[ "$name" != *"$expect"* ]]; then
      echo "$label: GPU $gpu is '$name', not the expected $expect" >&2
      exit 1
    fi
    need=$((cap + reserve))
    if (( free < need )); then
      echo "$label: only $free MiB free on $name, need $need MiB; not starting" >&2
      exit "$guard_exit"
    fi
    echo "$label: $free MiB free on $name ($uuid); starting with a $cap MiB cap"

    export CUDA_VISIBLE_DEVICES="$uuid"
    "$@" &
    child=$!
    trap 'kill -TERM "$child" 2>/dev/null || true; wait "$child"; exit $?' TERM INT

    # The first polls come before the program has made its CUDA context, so
    # nvidia-smi lists no row for it yet. That is not "no figure": say so only
    # if there is still none after the grace period, and say once, on the first
    # figure, that the cap is being watched.
    warned=0
    seen=0
    grace=60
    started=$SECONDS
    while kill -0 "$child" 2>/dev/null; do
      used="$("$smi" --id="$uuid" --query-compute-apps=pid,used_memory \
        --format=csv,noheader,nounits | awk -F', ' -v pid="$child" '$1 == pid { print $2 }' || true)"
      free="$("$smi" --id="$uuid" --query-gpu=memory.free --format=csv,noheader,nounits || true)"
      if [[ "$used" =~ ^[0-9]+$ ]]; then
        if (( ! seen )); then
          echo "$label: watching the $cap MiB cap ($used MiB used so far)"
          seen=1
        fi
        if (( used > cap )); then
          echo "$label: using $used MiB of VRAM, over the $cap MiB cap; stopping it" >&2
          kill -KILL "$child" 2>/dev/null || true
          wait "$child" || true
          exit "$guard_exit"
        fi
      elif (( ! seen && ! warned && SECONDS - started >= grace )); then
        echo "$label: nvidia-smi still gives no per-process VRAM figure after $grace s; only the free-VRAM floor applies" >&2
        warned=1
      fi
      if [[ "$free" =~ ^[0-9]+$ ]] && (( free < floor )); then
        echo "$label: only $free MiB free on $name; stopping to leave it to the display and other programs" >&2
        kill -KILL "$child" 2>/dev/null || true
        wait "$child" || true
        exit "$guard_exit"
      fi
      sleep 2 &
      wait $!
    done
    wait "$child"
  '';

  meta.mainProgram = "gpu-vram-guard";
}
