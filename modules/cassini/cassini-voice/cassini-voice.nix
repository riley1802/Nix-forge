# Cassini's voice: Chatterbox Turbo text-to-speech on the GTX 1660 SUPER,
# picked by Riley by ear on Dec 1 2026 over Qwen3-TTS and Kokoro.
#
# The voice is voice.flac, a 6.6 s clip that Qwen3-TTS VoiceDesign made from
# a text description (a low, steady male voice with a touch of warmth; no
# real person's voice). Chatterbox copies its timbre. Riley picked it by ear
# on Dec 17 2026 (seed 7103); the earlier clip (a calm British AI butler,
# picked Dec 1) is in git history.
#
# OpenAI-style API on 127.0.0.1:8092, loopback only, no key yet:
#   POST /v1/audio/speech  {"input": "...", "response_format": "mp3"}
#   GET  /v1/models, GET /health (503 while loading)
# See server.py for the formats and the timing headers.
#
# Measured on this card (Dec 1 2026): 0.6 s for the first sentence, 2.9 s
# for 10 s of speech, 3.4 GB of VRAM at peak (float32).
#
# Python packages come from PyPI into a uv venv in the state directory,
# pinned in requirements.txt (wheels only); it is rebuilt only when that
# file changes. The weights come from Hugging Face at a pinned revision,
# once. The first start therefore takes a few minutes; /health says when it
# is ready. packages/gpu-vram-guard runs it on the 1660 SUPER only (by
# UUID), so the RTX 3050 that drives the display is never used.
#
# Each start writes its output to /var/lib/cassini-voice/service.log (the
# start before it is kept as service.log.1), world-readable, because the
# GitHub runner cannot read the journal; tts-check prints it on failure.
#
# The first deploy ran it as a DynamicUser, which made /var/lib/jarvis-voice
# owned by "nobody". systemd 262 keeps such a directory on an id-mapped
# mount, and that mount is noexec, so PyTorch's own libraries in the venv
# could not load ("failed to map segment from shared object"). The state
# directory is therefore a fresh one, made by the fixed user: it was
# /var/lib/jarvis-voice-tts and became /var/lib/cassini-voice in the Dec 2026
# restructure (cassini/cassini-move moved it once, venv and weights included;
# the venv only points at the Nix store, so it needs no rebuild). The old one (about 6 GB of venv) is unused; removing it
# needs sudo. Each start still logs the mount flags and a test map of one
# torch library. There is no start limit: a unit locked out by it needs sudo
# to start again, and a deploy does not start a failed unit, so it retries
# every minute until it is up (exit 75 from the guard still stops it).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.cassini.cassini-voice;
  port = 8092;
  stateDir = "/var/lib/cassini-voice";
  smi = "${lib.getBin config.hardware.nvidia.package}/bin/nvidia-smi";

  # GTX 1660 SUPER, from `nvidia-smi -L` on this machine.
  gpu = "GPU-f2ae9716-6783-f900-4fed-c05b9cb3a6aa";
  # Peak was 3,460 MiB for 11 s of speech in the samples; longer pieces
  # (up to 350 characters) need more. The card has about 5.6 GiB free.
  capMiB = 5000;
  reserveMiB = 256;
  floorMiB = 128;
  guardExit = 75;

  # ResembleAI/chatterbox-turbo on Hugging Face, the revision the samples used.
  revision = "749d1c1a46eb10492095d68fbcf55691ccf137cd";

  python = pkgs.python312;
  requirements = ./requirements.txt;

  run = pkgs.writeShellApplication {
    name = "cassini-voice";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gpu-vram-guard
      pkgs.uv
    ];
    text = ''
      cd ${stateDir}
      if [[ -f service.log ]]; then mv -f service.log service.log.1; fi
      exec > >(tee service.log) 2>&1
      echo "cassini-voice starting $(date -Is)"
      export HOME=${stateDir} HF_HOME=${stateDir}/hf NUMBA_CACHE_DIR=${stateDir}/numba
      export UV_CACHE_DIR=${stateDir}/uv-cache UV_PYTHON_DOWNLOADS=never
      export HF_HUB_DISABLE_TELEMETRY=1 TOKENIZERS_PARALLELISM=false
      export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
      # PyPI wheels need libstdc++ and friends; libcuda comes from the driver.
      export LD_LIBRARY_PATH="${
        lib.makeLibraryPath [
          pkgs.stdenv.cc.cc.lib
          pkgs.zlib
          pkgs.libsndfile
        ]
      }:/run/opengl-driver/lib"

      # Rebuild the venv only when requirements.txt changes. The "fixed
      # user" mark rebuilt the one the DynamicUser first deploy made.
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
        uv pip install --python venv.new/bin/python --only-binary :all: -r "$want"
        echo "$mark" > venv.new/.requirements
        rm -rf venv uv-cache
        mv venv.new venv
      fi

      exec gpu-vram-guard --smi ${smi} --gpu ${gpu} --expect 1660 \
        --cap ${toString capMiB} --reserve ${toString reserveMiB} \
        --floor ${toString floorMiB} --label cassini-voice \
        -- venv/bin/python -I ${./server.py} \
        --host 127.0.0.1 --port ${toString port} \
        --voice ${./voice.flac} --revision ${revision} \
        --ffmpeg ${lib.getExe pkgs.ffmpeg-headless}
    '';
  };
in
{
  options.my.cassini.cassini-voice.enable =
    lib.mkEnableOption "Cassini's voice, Chatterbox Turbo text-to-speech on the GTX 1660 SUPER";

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.system.nvidia.enable;
        message = "cassini/cassini-voice needs system/nvidia (nixctl enable system/nvidia)";
      }
    ];

    # A fixed user (not DynamicUser) so the state directory and its
    # service.log are readable by the GitHub runner.
    # The same uid and gid the "jarvis-voice" user and group had, so the
    # state directory keeps its owner after the rename (Dec 2026).
    users.users.cassini-voice = {
      isSystemUser = true;
      uid = 972;
      group = "cassini-voice";
      home = stateDir;
    };
    users.groups.cassini-voice.gid = 968;

    systemd.services.cassini-voice = {
      description = "Cassini's voice: Chatterbox Turbo TTS (GTX 1660 SUPER)";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      # No start limit: a locked-out unit needs sudo to start again.
      startLimitIntervalSec = 0;
      serviceConfig = {
        User = "cassini-voice";
        Group = "cassini-voice";
        StateDirectory = "cassini-voice";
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
        # CUDA JIT and the driver need writable executable pages, and the
        # GPU device nodes are not visible inside a user namespace.
        MemoryDenyWriteExecute = false;
        PrivateUsers = false;
        PrivateDevices = false;
      };
    };
  };
}
