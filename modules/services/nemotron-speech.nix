# Nemotron Speech Streaming EN 0.6B on the RTX 3050: live speech to text, the
# "ears" for the voice assistant. NeMo-Speech.cpp server on 127.0.0.1:8089.
#
# The 3050 also drives the display, so packages/gpu-vram-guard runs it:
#   1. Before start it finds the 3050 by PCI address and refuses to start
#      unless at least capMiB + displayReserveMiB of VRAM is free.
#   2. While it runs, it reads its own VRAM use every 2 seconds and kills the
#      server if it goes over capMiB, or if free VRAM on the 3050 drops under
#      displayFloorMiB (something else needs the room).
# ggml has no hard VRAM limit on GeForce cards, so the cap is enforced by
# watching, not by the driver. A trip exits with code 75: the unit stays
# failed (no restart loop), and the deploy report lists it as a failed unit.
#
# API (OpenAI-compatible subset):
#   POST /v1/audio/transcriptions            whole files
#   WS   /v1/audio/transcriptions/realtime   live PCM16 audio
#   GET  /health, /ready, /v1/models
# The browser playground is on http://127.0.0.1:8089 from the desktop itself.
# https://github.com/NVIDIA/NeMo-Speech.cpp/blob/v0.3.0/docs/asr/configuration.md
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.nemotron-speech;
  port = 8089;

  # Weights are 730 MB; NVIDIA publishes no VRAM figure. 1.75 GB is the cap
  # Riley set. 1 GB stays free for the display on top of that at start.
  capMiB = 1792;
  displayReserveMiB = 1024;
  displayFloorMiB = 512;
  # Exit code packages/gpu-vram-guard uses for "stopped to protect the
  # GPU". Not restarted.
  guardExit = 75;

  # The display GPU (modules/desktop/plasma.nix uses pci-0000:02:00.0).
  displayGpuBusId = "00000000:02:00.0";

  # Q8_0 matches full precision: 2.31% WER on LibriSpeech test-clean offline
  # and streaming (transcribe.cpp). Pinned to the revision NeMo-Speech.cpp
  # v0.3.0 lists in models/index.json, with its size and sha256.
  model = pkgs.fetchurl {
    name = "nemotron-speech-streaming-en-0.6b.q8_0.gguf";
    url = "https://huggingface.co/nvidia/nemotron-speech-streaming-en-0.6b/resolve/ebe59e5a817142986528bbbee5dba8db7b38ed50/nemotron-speech-streaming-en-0.6b.q8_0.gguf";
    hash = "sha256-2aAYmNKmEch2TiOhwvRecLvVpCXcTek2kqyVHdYDgS0=";
  };

  settings = (pkgs.formats.yaml { }).generate "nemotron-speech.yaml" {
    http = {
      host = "127.0.0.1";
      inherit port;
      threads = 4;
      # Long uploads are the one way to make it use much more memory.
      max-upload-mb = 100;
      playground = true;
      access-log = false;
    };
    asr = {
      enabled = true;
      # CUDA_VISIBLE_DEVICES below leaves only the 3050, so it is index 0.
      backend.gpu = 0;
      model.path = "${model}";
      # Right context 13 = 1.12 s chunks, the most accurate setting
      # (average WER 6.93 vs 7.67 at the 0.16 s default; meetings 11.73 vs
      # 14.71). Words arrive about a second behind speech. 6 = 0.56 s.
      streaming.rnnt_right_context = 13;
      # One person talking. Fewer resident stream slots and smaller batches
      # keep VRAM down (defaults are 16 slots and batches of 1024).
      batching = {
        state_arena_slots = 4;
        max_batch_size = 4;
      };
    };
  };

  run = pkgs.writeShellScript "nemotron-speech-run" ''
    exec ${lib.getExe pkgs.gpu-vram-guard} \
      --smi ${lib.getBin config.hardware.nvidia.package}/bin/nvidia-smi \
      --gpu ${displayGpuBusId} --expect 3050 \
      --cap ${toString capMiB} --reserve ${toString displayReserveMiB} \
      --floor ${toString displayFloorMiB} --label nemotron-speech \
      -- ${lib.getExe pkgs.nemo-speech-cpp} serve --config ${settings}
  '';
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

    systemd.services.nemotron-speech = {
      description = "Nemotron Speech Streaming speech-to-text (RTX 3050)";
      after = [ "network.target" ];
      wantedBy = [ "multi-user.target" ];
      # Three failed starts in 10 minutes and it stays down until the next
      # deploy or reboot, so a crash loop shows up as a failed unit.
      startLimitIntervalSec = 600;
      startLimitBurst = 3;
      environment.HOME = "/var/lib/nemotron-speech";
      serviceConfig = {
        DynamicUser = true;
        StateDirectory = "nemotron-speech";
        WorkingDirectory = "/var/lib/nemotron-speech";
        ExecStart = run;
        Restart = "on-failure";
        RestartSec = 10;
        RestartPreventExitStatus = [ guardExit ];
        TimeoutStopSec = 20;
        # System RAM, separate from the VRAM guard.
        MemoryMax = "3G";
        # CUDA JIT and the driver need writable executable pages, and the
        # GPU device nodes are not visible inside a user namespace.
        MemoryDenyWriteExecute = false;
        PrivateUsers = false;
        PrivateDevices = false;
      };
    };
  };
}
