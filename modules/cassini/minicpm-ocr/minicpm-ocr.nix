# MiniCPM-OCR 1.0 on the desktop: llama.cpp recognition (GPU, idle unload)
# plus a CPU PaddleX layout step (OpenBMB minicpm-ocr SDK).
#
# gpu, gpuName, capMiB and idleSeconds have no defaults: hosts/nixos sets them
# (GTX 1660 SUPER next to cassini-voice, Q6_K, context 4096, idle unload 5 min).
# Recognition: 127.0.0.1:<port> (llama-server). Parse API: 127.0.0.1:<parsePort>.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.cassini.minicpm-ocr;
  hp = config.my.monitoring.homepage.link;
  stateDir = "/var/lib/minicpm-ocr";
  guardExit = 75;
  user = "minicpm-ocr";
in
{
  options.my.cassini.minicpm-ocr = {
    enable = lib.mkEnableOption "MiniCPM-OCR document recognition and layout parse (Cassini)";
    gpu = lib.mkOption {
      type = lib.types.str;
      example = "00000000:02:00.0";
      description = "PCI bus id or UUID of the GPU that runs recognition, as nvidia-smi prints them.";
    };
    gpuName = lib.mkOption {
      type = lib.types.str;
      example = "3050";
      description = "Substring of that GPU's name, checked before start.";
    };
    capMiB = lib.mkOption {
      type = lib.types.ints.positive;
      description = "VRAM cap for gpu-vram-guard on the recognition GPU, in MiB.";
    };
    idleSeconds = lib.mkOption {
      type = lib.types.ints.positive;
      description = "Seconds for llama-server --sleep-idle-seconds: after idle, the model and KV unload and the next request reloads. The parse service /health URL does not reset the timer.";
    };
    reserveMiB = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 1024;
      description = "VRAM that must stay free on top of the cap at start.";
    };
    floorMiB = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 512;
      description = "Recognition is stopped if free VRAM on the GPU drops under this.";
    };
    port = lib.mkOption {
      type = lib.types.port;
      default = 8112;
      description = "llama-server recognition port (loopback only).";
    };
    parsePort = lib.mkOption {
      type = lib.types.port;
      default = 8113;
      description = "HTTP parse API (layout + markdown, loopback; Tailscale Serve on the tailnet).";
    };
  };

  config = lib.mkMerge [
    {
      # MiniCPM-OCR recognition (llama-server) and parse API. Declared even when off, so network/tailscale turns the
      # route off (tailscaled keeps a route until it is turned off).
      my.network.tailscale.routes = lib.mkOrder 640 [
        {
          inherit (cfg) port;
          on = cfg.enable;
        }
        {
          port = cfg.parsePort;
          on = cfg.enable;
        }
      ];
    }
    (lib.mkIf cfg.enable {
      # Homepage card (monitoring/homepage); the number keeps its place on the page.
      my.monitoring.homepage.cards.AI = lib.mkOrder 550 [
        (hp.card "MiniCPM-OCR" {
          icon = hp.icon "text-box-search-outline";
          href = hp.serve config.my.cassini.minicpm-ocr.parsePort;
          description = "Document OCR for Cassini";
          siteMonitor = hp.local config.my.cassini.minicpm-ocr.parsePort "/health";
        })
      ];

    })
    (lib.mkIf cfg.enable (
      let
        smi = "${lib.getBin config.hardware.nvidia.package}/bin/nvidia-smi";
        python = pkgs.python312;
        requirements = ./requirements.txt;

        modelQ6 = pkgs.fetchurl {
          name = "MiniCPM-OCR-1_0-Q6_K.gguf";
          url = "https://huggingface.co/openbmb/MiniCPM-OCR-1.0-gguf/resolve/main/MiniCPM-OCR-1_0-Q6_K.gguf";
          hash = "sha256-l81gO+KrSIuCwGWE6OUx5n3Q5VFRZ8/zBXNcSNDxqrw=";
        };

        modelMmproj = pkgs.fetchurl {
          name = "mmproj-model-f16-4x.gguf";
          url = "https://huggingface.co/openbmb/MiniCPM-OCR-1.0-gguf/resolve/main/mmproj-model-f16-4x.gguf";
          hash = "sha256-zu2CJhs7E4DDFl+LN8EBF6UAk74TYsv+62kvoDZERoI=";
        };

        recognitionStart = pkgs.writeShellScript "minicpm-ocr-recognition" ''
          export LLAMA_CACHE=${stateDir}/cache
          exec ${lib.getExe pkgs.gpu-vram-guard} \
            --smi ${smi} \
            --gpu ${cfg.gpu} --expect ${lib.escapeShellArg cfg.gpuName} \
            --cap ${toString cfg.capMiB} --reserve ${toString cfg.reserveMiB} \
            --floor ${toString cfg.floorMiB} --label minicpm-ocr \
            -- ${pkgs.llama-cpp-upstream}/bin/llama-server \
            --host 127.0.0.1 --port ${toString cfg.port} \
            -m ${modelQ6} --mmproj ${modelMmproj} \
            --alias minicpm-ocr \
            -c 4096 -np 1 -ngl 99 \
            --jinja --reasoning off \
            --sleep-idle-seconds ${toString cfg.idleSeconds}
        '';

        parseRun = pkgs.writeShellApplication {
          name = "minicpm-ocr-parse";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.uv
          ];
          text = ''
            cd ${stateDir}
            export HOME=${stateDir}
            export HF_HOME=${stateDir}/hf
            export UV_CACHE_DIR=${stateDir}/uv-cache
            export UV_PYTHON_DOWNLOADS=never
            export HF_HUB_DISABLE_TELEMETRY=1
            export TOKENIZERS_PARALLELISM=false
            export PADDLE_PDX_DISABLE_MODEL_SOURCE_CHECK=True

            want="${requirements}"
            mark="$want fixed user"
            if [[ ! -x venv/bin/python || "$(cat venv/.requirements 2>/dev/null)" != "$mark" ]]; then
              echo "minicpm-ocr-parse: installing Python packages (first start or new requirements)"
              rm -rf venv.new
              uv venv --python ${python}/bin/python3.12 venv.new
              uv pip install --python venv.new/bin/python --only-binary :all: -r "$want"
              echo "$mark" > venv.new/.requirements
              rm -rf venv uv-cache
              mv venv.new venv
            fi

            exec venv/bin/python -I ${./parse.py} \
              --host 127.0.0.1 --port ${toString cfg.parsePort} \
              --recognition-port ${toString cfg.port} \
              --work-dir ${stateDir}/work \
              --minicpmvocr venv/bin/minicpmvocr
          '';
        };
      in
      {
        assertions = [
          {
            assertion = config.my.system.nvidia.enable;
            message = "cassini/minicpm-ocr needs system/nvidia (nixctl enable system/nvidia)";
          }
        ];

        # Phone alert when this stops answering (monitoring/whats-running).
        my.monitoring.whats-running.checks.MiniCPM-OCR = {
          url = "http://127.0.0.1:${toString cfg.parsePort}/health";
          unit = "minicpm-ocr-parse.service";
        };

        users.users.${user} = {
          isSystemUser = true;
          group = user;
          home = stateDir;
          createHome = true;
        };
        users.groups.${user} = { };

        networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
          cfg.port
          cfg.parsePort
        ];

        systemd = {
          tmpfiles.settings.minicpm-ocr = {
            "${stateDir}/cache".d = {
              mode = "0755";
              inherit user;
              group = user;
            };
            "${stateDir}/venv".d = {
              mode = "0755";
              inherit user;
              group = user;
            };
            "${stateDir}/work".d = {
              mode = "0755";
              inherit user;
              group = user;
            };
          };

          services.minicpm-ocr = {
            description = "MiniCPM-OCR recognition (llama.cpp on GPU)";
            after = [ "network.target" ];
            wantedBy = [ "multi-user.target" ];
            environment.HOME = stateDir;
            serviceConfig = {
              User = user;
              Group = user;
              WorkingDirectory = stateDir;
              ExecStart = recognitionStart;
              Restart = "on-failure";
              RestartSec = 10;
              RestartPreventExitStatus = [ guardExit ];
              TimeoutStopSec = 120;
              MemoryMax = "8G";
              MemoryDenyWriteExecute = false;
              PrivateUsers = false;
              PrivateDevices = false;
            };
          };

          services.minicpm-ocr-parse = {
            description = "MiniCPM-OCR layout and markdown parse API";
            after = [
              "network-online.target"
              "minicpm-ocr.service"
            ];
            wants = [ "network-online.target" ];
            wantedBy = [ "multi-user.target" ];
            serviceConfig = {
              User = user;
              Group = user;
              WorkingDirectory = stateDir;
              ExecStart = lib.getExe parseRun;
              Restart = "on-failure";
              RestartSec = 10;
              TimeoutStopSec = 120;
              MemoryMax = "8G";
              ProtectSystem = "strict";
              # strict makes / read-only; the venv, uv cache, Hugging Face and
              # Paddle downloads and the work folder are all under the state dir.
              ReadWritePaths = [ stateDir ];
              ProtectHome = true;
              PrivateTmp = true;
              NoNewPrivileges = true;
            };
          };
        };
      }
    ))
  ];
}
