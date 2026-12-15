# Nemotron Speech Streaming EN 0.6B on the RTX 3050: live speech-to-text for
# the voice assistant. NeMo toolkit 3.0.0, float32, ~0.16 s chunks, 3 GiB VRAM
# cap, OpenAI-style API on 127.0.0.1:8089 (GET /health, /ready, /v1/models;
# POST /v1/audio/transcriptions; WS /v1/audio/transcriptions/realtime).
#
# A fixed user (not DynamicUser): an earlier DynamicUser deploy left jarvis-voice's
# state directory on an id-mapped noexec mount and PyTorch could not map its
# libraries. The same trap applies if an old /var/lib/nemotron-speech from
# DynamicUser is still mounted that way.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.nemotron-speech;
  port = 8089;
  stateDir = "/var/lib/nemotron-speech";
  smi = "${lib.getBin config.hardware.nvidia.package}/bin/nvidia-smi";
  displayGpuBusId = "00000000:02:00.0";
  capMiB = 3072;
  reserveMiB = 1024;
  floorMiB = 512;
  guardExit = 75;

  model = pkgs.fetchurl {
    name = "nemotron-speech-streaming-en-0.6b.nemo";
    url = "https://huggingface.co/nvidia/nemotron-speech-streaming-en-0.6b/resolve/ebe59e5a817142986528bbbee5dba8db7b38ed50/nemotron-speech-streaming-en-0.6b.nemo";
    hash = "sha256-KDY4BUxE9nlOdP6a+QSNeKbZ1sBYwSExhWx4WaYqyc0=";
  };

  python = pkgs.python312;
  requirements = ./requirements.txt;

  run = pkgs.writeShellApplication {
    name = "nemotron-speech";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gpu-vram-guard
      pkgs.uv
    ];
    text = ''
      cd ${stateDir}
      if [[ -f service.log ]]; then mv -f service.log service.log.1; fi
      exec > >(tee service.log) 2>&1
      echo "nemotron-speech starting $(date -Is)"
      export HOME=${stateDir} HF_HOME=${stateDir}/hf NUMBA_CACHE_DIR=${stateDir}/numba
      export UV_CACHE_DIR=${stateDir}/uv-cache UV_PYTHON_DOWNLOADS=never
      export HF_HUB_DISABLE_TELEMETRY=1 TOKENIZERS_PARALLELISM=false
      export WANDB_MODE=disabled
      export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
      export LD_LIBRARY_PATH="${
        lib.makeLibraryPath [
          pkgs.stdenv.cc.cc.lib
          pkgs.zlib
          pkgs.libsndfile
        ]
      }:/run/opengl-driver/lib"

      want="${requirements}"
      mark="$want fixed user"
      echo "running as $(id -un) ($(id -u)); mounts of / and the state directory:"
      grep -E " (/|${stateDir}|/var/lib) " /proc/self/mountinfo || true
      lib=venv/lib/python3.12/site-packages/torch/lib/libtorch_global_deps.so
      if [[ -f $lib ]]; then
        ${python}/bin/python3 -I -c '
      import mmap, os, sys
      fd = os.open(sys.argv[1], os.O_RDONLY)
      try:
          mmap.mmap(fd, 4096, prot=mmap.PROT_READ | mmap.PROT_EXEC)
          print("test map of a torch library with exec: ok")
      except OSError as e:
          print("test map of a torch library with exec failed:", e)
      ' "$lib" || true
      fi
      if [[ ! -x venv/bin/python || "$(cat venv/.requirements 2>/dev/null)" != "$mark" ]]; then
        echo "installing the Python packages (first start or new requirements)"
        rm -rf venv.new
        uv venv --python ${python}/bin/python3.12 venv.new
        uv pip install --python venv.new/bin/python --only-binary :all: --no-binary antlr4-python3-runtime --index-strategy unsafe-best-match -r "$want"
        echo "$mark" > venv.new/.requirements
        rm -rf venv uv-cache
        mv venv.new venv
      fi

      exec gpu-vram-guard --smi ${smi} --gpu ${displayGpuBusId} --expect 3050 \
        --cap ${toString capMiB} --reserve ${toString reserveMiB} \
        --floor ${toString floorMiB} --label nemotron-speech \
        -- venv/bin/python -I ${./server.py} \
        --model ${model} --config ${./cache_aware_rnnt.yaml} \
        --host 127.0.0.1 --port ${toString port}
    '';
  };
in
{
  options.my.services.nemotron-speech.enable =
    lib.mkEnableOption "Nemotron Speech Streaming speech-to-text on the RTX 3050";

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.hardware.nvidia.enable;
        message = "services/nemotron-speech needs hardware/nvidia (nixctl enable hardware/nvidia)";
      }
    ];

    users.users.nemotron-speech = {
      isSystemUser = true;
      group = "nemotron-speech";
      home = stateDir;
    };
    users.groups.nemotron-speech = { };

    systemd.services.nemotron-speech = {
      description = "Nemotron Speech Streaming speech-to-text (RTX 3050)";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      startLimitIntervalSec = 0;
      serviceConfig = {
        User = "nemotron-speech";
        Group = "nemotron-speech";
        StateDirectory = "nemotron-speech";
        StateDirectoryMode = "0755";
        UMask = "0022";
        WorkingDirectory = stateDir;
        ExecStart = lib.getExe run;
        Restart = "on-failure";
        RestartSec = 60;
        RestartPreventExitStatus = [ guardExit ];
        TimeoutStopSec = 20;
        MemoryMax = "8G";
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        NoNewPrivileges = true;
        MemoryDenyWriteExecute = false;
        PrivateUsers = false;
        PrivateDevices = false;
      };
    };
  };
}
