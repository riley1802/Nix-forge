# One-off voice samples for picking Jarvis's voice. Not a voice service.
#
# Riley asked (Dec 1 2026) for samples made on this desktop's GPU of
# Qwen3-TTS VoiceDesign and Chatterbox Turbo, with speed numbers. This
# module runs that job once after the deploy, then nothing stays running:
#   1. Qwen3-TTS 1.7B VoiceDesign on the GTX 1660 SUPER (float16; bfloat16
#      if float16 breaks). The voice is made from a text description
#      (sample.py QWEN_INSTRUCT), not cloned from anyone.
#   2. Chatterbox Turbo on the GTX 1660 SUPER, using the Qwen clip as its
#      voice reference so both engines are heard with the same voice.
# One model at a time. GPU runs go through packages/gpu-vram-guard on the
# 1660 SUPER only (by UUID), so the RTX 3050 that drives the display is
# never touched. The guard refuses to start without enough free VRAM;
# log.txt shows what each program on the card was using first.
# Run 2026-12-01b made both on the CPU, because d1-2B held 3 GB of the card
# then (d1 is removed since). Those CPU results stay in out/2026-12-01b and
# are not made again; if Qwen fails on the GPU, Chatterbox uses that run's
# Qwen clip as its voice.
#
# Python packages come from PyPI into throwaway uv venvs, pinned in
# qwen-requirements.txt and chatterbox-requirements.txt (wheels only).
# Weights come from Hugging Face. Venvs and caches are deleted at the end.
#
# Results: /var/lib/jarvis-voice-samples/out/<runId>/ (world-readable, so
# .github/workflows/voice-samples.yml can upload them as an artifact):
#   <n>-<engine>-1660.wav       the clip
#   <n>-<engine>-1660.json      timings, VRAM peak, errors (see sample.py)
#   <n>-<engine>-1660.mp3       a small copy that voice-samples.yml prints
#   <n>-...transcript.txt       what Nemotron Speech heard (a check)
#   log.txt, done
# The job always exits 0; a failed sample shows in its .json and log.txt.
#
# To run again, change runId. Once Riley picks a voice, remove this module,
# its enable line, the workflow, the jarvis-voice user and
# /var/lib/jarvis-voice-samples.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.jarvis-voice-samples;

  runId = "2026-12-01d";
  # The CPU run, kept for its Qwen clip.
  cpuRunDir = "${stateDir}/out/2026-12-01b";
  stateDir = "/var/lib/jarvis-voice-samples";
  outDir = "${stateDir}/out/${runId}";

  # GTX 1660 SUPER (same UUID as services/spark).
  gpuUuid = "GPU-f2ae9716-6783-f900-4fed-c05b9cb3a6aa";
  smi = "${lib.getBin config.hardware.nvidia.package}/bin/nvidia-smi";

  python = pkgs.python312;

  job = pkgs.writeShellApplication {
    name = "jarvis-voice-samples";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.ffmpeg-headless
      pkgs.gnugrep
      pkgs.sox
      pkgs.uv
    ];
    text = ''
      out=${outDir}
      work=${stateDir}/work
      install -d -m 0755 ${stateDir}/out "$out"
      exec > >(tee -a "$out/log.txt") 2>&1
      cleanup() {
        rm -rf "$work"
        date -Is > "$out/done"
        echo "== finished $(date -Is)"
      }
      trap cleanup EXIT
      echo "== jarvis-voice-samples run ${runId}, $(date -Is)"

      # Venvs, pip wheels and model weights need about 20 GB while it runs.
      avail="$(df --output=avail -BG ${stateDir} | tail -n 1 | tr -dc 0-9)"
      if (( avail < 30 )); then
        echo "!! only $avail GB free on ${stateDir}, need 30 GB; not running"
        exit 0
      fi
      ${smi} --query-gpu=index,name,uuid,memory.used,memory.free --format=csv || true

      rm -rf "$work"
      install -d -m 0700 "$work" "$work/home"
      export HOME="$work/home" HF_HOME="$work/hf" NUMBA_CACHE_DIR="$work/numba"
      export UV_CACHE_DIR="$work/uv-cache" UV_PYTHON_DOWNLOADS=never
      export HF_HUB_DISABLE_TELEMETRY=1 TOKENIZERS_PARALLELISM=false
      # Less VRAM lost to fragmentation in PyTorch's allocator.
      export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
      # PyPI wheels need libstdc++ and friends; libcuda comes from the driver.
      export LD_LIBRARY_PATH="${
        lib.makeLibraryPath [
          pkgs.stdenv.cc.cc.lib
          pkgs.zlib
          pkgs.libsndfile
        ]
      }:/run/opengl-driver/lib"

      venv() {
        echo "== installing $1"
        uv venv --python ${python}/bin/python3.12 "$work/venv-$1"
        uv pip install --python "$work/venv-$1/bin/python" --only-binary :all: -r "$2"
      }

      # gpu <cap MiB> <name> <sample.py args...>: one run on the 1660 SUPER.
      # The card is about 5.6 GiB usable with nothing on it (5676 MiB free
      # on Dec 1, beside a 68 MiB llama-server), so a cap plus the 128 MiB
      # reserve must stay under that. Run c stopped Qwen at 5110 MiB, over
      # a 5100 MiB cap, while it made the whole script.
      gpu() {
        local cap="$1" name="$2"
        shift 2
        echo "== $name on the GTX 1660 SUPER (cap $cap MiB)"
        ${smi} --id=${gpuUuid} --query-gpu=memory.used,memory.free --format=csv || true
        ${smi} --id=${gpuUuid} --query-compute-apps=pid,process_name,used_memory --format=csv || true
        local rc=0
        gpu-vram-guard --smi ${smi} --gpu ${gpuUuid} --expect 1660 \
          --cap "$cap" --reserve 128 --floor 128 --label "$name" \
          -- "$@" --device cuda --smi ${smi} --out "$out" --name "$name" || rc=$?
        echo "== $name exit $rc"
        return "$rc"
      }

      sample=${./sample.py}

      # 1. Qwen3-TTS VoiceDesign.
      ref=""
      if venv qwen ${./qwen-requirements.txt}; then
        q=("$work/venv-qwen/bin/python" -I "$sample" --engine qwen)
        rc=0
        gpu 5500 1-qwen3-tts-1660 "''${q[@]}" --dtype float16 || rc=$?
        if (( rc == 1 )); then
          mv "$out/1-qwen3-tts-1660.json" "$out/1-qwen3-tts-1660-float16-failed.json" || true
          gpu 5500 1-qwen3-tts-1660 "''${q[@]}" --dtype bfloat16 || true
        fi
      else
        echo "!! qwen install failed"
      fi
      for f in "$out/1-qwen3-tts-1660.wav" "${cpuRunDir}/1-qwen3-tts-cpu.wav"; do
        if [[ -z "$ref" && -f "$f" ]]; then ref="$f"; fi
      done
      rm -rf "$work/venv-qwen" "$work/hf"

      # 2. Chatterbox Turbo, same script, Qwen's voice if there is one.
      if venv chatterbox ${./chatterbox-requirements.txt}; then
        c=("$work/venv-chatterbox/bin/python" -I "$sample" --engine chatterbox --dtype float32)
        if [[ -n "$ref" ]]; then
          echo "== Chatterbox voice reference: $ref"
          c+=(--ref "$ref")
        fi
        gpu 4000 2-chatterbox-turbo-1660 "''${c[@]}" || true
      else
        echo "!! chatterbox install failed"
      fi

      # What Nemotron Speech (services/nemotron-speech) hears in each clip.
      for f in "$out"/*.wav; do
        [[ -f "$f" ]] || continue
        ffmpeg -loglevel error -y -i "$f" -ar 16000 -ac 1 "$work/16k.wav"
        curl -sS --max-time 120 -F file=@"$work/16k.wav" -F model=nemotron \
          http://127.0.0.1:8089/v1/audio/transcriptions > "''${f%.wav}.transcript.txt" || true
        # Small copies for voice-samples.yml to print (artifact downloads
        # are not reachable from where the clips are collected).
        ffmpeg -loglevel error -y -i "$f" -c:a libmp3lame -b:a 96k "''${f%.wav}.mp3"
      done
      ls -la "$out"
    '';
  };
in
{
  options.my.services.jarvis-voice-samples.enable =
    lib.mkEnableOption "the one-off Jarvis voice sample job (Qwen3-TTS and Chatterbox Turbo)";

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.hardware.nvidia.enable;
        message = "services/jarvis-voice-samples needs hardware/nvidia (nixctl enable hardware/nvidia)";
      }
    ];

    # A fixed user (not DynamicUser) so the results directory can be
    # world-readable for the GitHub runner.
    users.users.jarvis-voice = {
      isSystemUser = true;
      group = "jarvis-voice";
      home = stateDir;
    };
    users.groups.jarvis-voice = { };

    systemd.services.jarvis-voice-samples = {
      description = "One-off Jarvis voice samples, run ${runId}";
      after = [
        "network-online.target"
        "nemotron-speech.service"
      ];
      wants = [ "network-online.target" ];
      # Runs once per runId; a reboot does not run it again.
      unitConfig.ConditionPathExists = "!${outDir}/done";
      path = [ pkgs.gpu-vram-guard ];
      serviceConfig = {
        Type = "oneshot";
        User = "jarvis-voice";
        Group = "jarvis-voice";
        StateDirectory = "jarvis-voice-samples";
        StateDirectoryMode = "0755";
        UMask = "0022";
        ExecStart = lib.getExe job;
        TimeoutStartSec = "3h";
        MemoryMax = "75%";
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        NoNewPrivileges = true;
        # CUDA JIT and the driver need writable executable pages, and the
        # GPU device nodes are not visible inside a user namespace.
        MemoryDenyWriteExecute = false;
        PrivateUsers = false;
        PrivateDevices = false;
      };
    };

    # Started by the deploy that changes runId. This small unit only queues
    # the job (--no-block), so the deploy does not wait the half hour the
    # job takes. A changed timer was not started again on the second run,
    # so this replaced it. runId must change a [Service] line (RUN_ID here):
    # switch does not restart a unit whose only change is its Description.
    systemd.services.jarvis-voice-samples-start = {
      description = "Queue the one-off Jarvis voice samples, run ${runId}";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      environment.RUN_ID = runId;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.systemd}/bin/systemctl start --no-block jarvis-voice-samples.service";
      };
    };
  };
}
