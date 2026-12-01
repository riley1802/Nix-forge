# Fluid Speech Pro: the more accurate speech-to-text model, for files and
# transcription on demand (Nemotron in services/nemotron-speech is the live
# one). parakeet.cpp server on 127.0.0.1:8090.
#
# Off for now. Turning it on needs three choices, which have no defaults on
# purpose: which GPU runs it (gpu and gpuName) and its VRAM cap (capMiB).
# packages/gpu-vram-guard enforces them the same way as for Nemotron.
#
# API (OpenAI-compatible): POST /v1/audio/transcriptions
# https://github.com/mudler/parakeet.cpp/tree/v0.6.1/examples/server
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.fluid-speech;
  port = 8090;
  stateDir = "/var/lib/fluid-speech";
  # Same as packages/gpu-vram-guard's "stopped to protect the GPU".
  guardExit = 75;

  # Q8_0 of Fluid Speech Pro (Parakeet TDT, 25 European languages), 940 MB.
  # Hugging Face publishes no checksum this repo could read, so the hash is a
  # placeholder: the first build after turning this on fails and prints the
  # real one, which then goes here. Nothing is fetched while this is off.
  model = pkgs.fetchurl {
    name = "fluid-speech-pro-q8_0.gguf";
    url = "https://huggingface.co/FluidVoice-Labs/fluid-speech-pro-gguf/resolve/main/fluid-speech-pro-q8_0.gguf";
    hash = lib.fakeHash;
  };

  run = pkgs.writeShellScript "fluid-speech-run" ''
    exec ${lib.getExe pkgs.gpu-vram-guard} \
      --smi ${lib.getBin config.hardware.nvidia.package}/bin/nvidia-smi \
      --gpu ${cfg.gpu} --expect ${lib.escapeShellArg cfg.gpuName} \
      --cap ${toString cfg.capMiB} --reserve ${toString cfg.reserveMiB} \
      --floor ${toString cfg.floorMiB} --label fluid-speech \
      -- ${lib.getExe pkgs.parakeet-cpp} --model ${model} \
      --host 127.0.0.1 --port ${toString port} --threads 4 \
      --cache-dir ${stateDir}/cache
  '';
in
{
  options.my.services.fluid-speech = {
    enable = lib.mkEnableOption "Fluid Speech Pro speech-to-text (parakeet.cpp)";
    gpu = lib.mkOption {
      type = lib.types.str;
      example = "00000000:02:00.0";
      description = "PCI bus id or UUID of the GPU that runs it, as nvidia-smi prints them.";
    };
    gpuName = lib.mkOption {
      type = lib.types.str;
      example = "3050";
      description = "Part of that GPU's name, checked before start.";
    };
    capMiB = lib.mkOption {
      type = lib.types.ints.positive;
      description = "Most VRAM it may use, in MiB.";
    };
    reserveMiB = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 1024;
      description = "VRAM that must stay free on top of the cap at start (the Nemotron value; lower on a card with no display).";
    };
    floorMiB = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 512;
      description = "It is stopped if free VRAM on the GPU drops under this.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.hardware.nvidia.enable;
        message = "services/fluid-speech needs hardware/nvidia (nixctl enable hardware/nvidia)";
      }
    ];

    systemd.services.fluid-speech = {
      description = "Fluid Speech Pro speech-to-text";
      after = [ "network.target" ];
      wantedBy = [ "multi-user.target" ];
      startLimitIntervalSec = 600;
      startLimitBurst = 3;
      environment.HOME = stateDir;
      serviceConfig = {
        DynamicUser = true;
        StateDirectory = "fluid-speech";
        WorkingDirectory = stateDir;
        ExecStart = run;
        Restart = "on-failure";
        RestartSec = 10;
        RestartPreventExitStatus = [ guardExit ];
        TimeoutStopSec = 20;
        MemoryMax = "4G";
        # CUDA JIT and the driver need writable executable pages, and the
        # GPU device nodes are not visible inside a user namespace.
        MemoryDenyWriteExecute = false;
        PrivateUsers = false;
        PrivateDevices = false;
      };
    };
  };
}
