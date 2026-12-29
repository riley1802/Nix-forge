# Qwen4 on this desktop: the shared part of the two servers, one per NVIDIA card.
# Turn them on and off with agents/qwen4-3050 and agents/qwen4-1660.
# Riley's pick, Dec 29 2026, after a benchmark of this exact setup
# (docs/guides/qwen4-desktop.md): the 2-bit model, 256K of context on the
# RTX 3050 and 128K on the GTX 1660 SUPER, one switch per card.
#
# - Engine: PolyStrata, pinned (packages/polystrata.nix).
# - Both servers read the same model file (STRATA_POLY_MIRROR=0), so two copies
#   don't need the RAM twice. Most of the context sits in RAM
#   (--kv-resident), or it wouldn't fit on a 6 GB card.
# - Each server listens on 127.0.0.1 only. Tailscale Serve gives HTTPS on the
#   same port of the tailnet name (modules/network/tailscale.nix).
# - Nothing is loaded until the first request, and the model leaves the card
#   again after that card's idleUnload seconds.
# - The key is the agenix file secrets/cassini-hub-polystrata.age, the same key
#   Minty's PolyStrata takes. systemd hands it to the server; it is never in
#   the store, on a command line or in a log.
# - Logs are files in /var/log/qwen4, not the journal: the journal gateway
#   serves the journal on the tailnet with no sign-in.
# - Model files (35 GB) are in /var/lib/qwen4/models, not in the store.
#   qwen4-files gets them from Hugging Face at a pinned commit, or copies them
#   from seedDir, and checks their sha256. A timer starts it, so a deploy
#   doesn't wait for 35 GB; it starts the servers when it is done.
#
# https://github.com/simplexai-labs/PolyStrata
# https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.agents.qwen4;
  hp = config.my.monitoring.homepage.link;
  on = lib.filterAttrs (_: server: server.enable) cfg.servers;
  polystrata = pkgs.callPackage ../../packages/polystrata.nix { };

  state = "/var/lib/qwen4";
  logs = "/var/log/qwen4";
  models = "${state}/models";
  seed = "/run/qwen4-seed";

  repo = "https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF/resolve/5b8788d17dd22efd7ba0b78c05ac2d02ce35a121";
  files = {
    # The 2-bit model, 13.4 GB.
    "model.gguf" = {
      url = "${repo}/Qwen4-35B-A3B-GSQ-RCO-IQ2_S-00001-of-00002.gguf";
      sha256 = "d7d93422aa6c6dc9b98aec2e641f4d623c01345e51a7252056694c794e09af11";
    };
    # Its n-gram table, 21.8 GB, read straight from the SSD.
    "ngram-Q8_0.gguf" = {
      url = "${repo}/ngram/Qwen4-35B-A3B-ngram-Q8_0.gguf";
      sha256 = "537fac733dd303202d4d13e517fd27eb0726b4e6452a45ae6540fa5db067ba0e";
    };
  };
  # Its name changes with the files, so new files are fetched before a start.
  ready = "${models}/ready-${
    builtins.substring 0 12 (builtins.hashString "sha256" (builtins.toJSON files))
  }";

  getFiles = pkgs.writeShellApplication {
    name = "qwen4-files";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      polystrata
    ];
    text = ''
      cd ${models}
      if [ -e ${ready} ]; then exit 0; fi
      get() { # NAME URL SHA256
        if [ -e "$1" ] && echo "$3  $1" | sha256sum --check --status; then return; fi
        if [ -e "${seed}/$1" ]; then
          echo "copying $1"
          cp "${seed}/$1" "$1.part"
          if echo "$3  $1.part" | sha256sum --check --status; then
            mv "$1.part" "$1"
            return
          fi
          echo "the local copy of $1 has the wrong checksum, downloading it"
          rm "$1.part"
        fi
        echo "downloading $1"
        curl --fail --location --silent --show-error --retry 10 --retry-all-errors \
          --continue-at - --output "$1.part" "$2"
        if ! echo "$3  $1.part" | sha256sum --check --status; then
          rm "$1.part"
          echo "$1 has the wrong checksum" >&2
          exit 1
        fi
        mv "$1.part" "$1"
      }
      ${lib.concatStrings (
        lib.mapAttrsToList (name: file: ''
          get ${name} ${file.url} ${file.sha256}
        '') files
      )}
      polystrata-tokenizer --gguf model.gguf --out ${models}
      rm -f ready-*
      touch ${ready}
    '';
  };

  engineConfig =
    name: server:
    pkgs.writeText "qwen4-${name}.json" (
      builtins.toJSON {
        exe = "${polystrata}/engine/strata-poly";
        cwd = "${state}/${name}";
        log = "${logs}/${name}-engine.log";
        tokenizer = "${models}/tokenizer";
        model_name = "qwen4-35b-a3b-ista-iq2s";
        arch = "qwen4exp";
        lib_dirs = [
          "${polystrata}/lib"
          "/run/opengl-driver/lib"
        ];
        inherit (server) gpu;
        gpus_asked = true;
        open_browser = false;
        env.STRATA_POLY_MIRROR = "0";
        idle_unload_s = server.idleUnload;
        min_free_vram_mib = 4500;
        args = [
          "--model"
          "${models}/model.gguf"
          "--ple-gguf"
          "${models}/ngram-Q8_0.gguf"
          "--ple-direct"
          "--max-context"
          (toString server.context)
          "--kv"
          "q8_0"
          "--kv-resident"
          "32768"
          "--expert-profile"
          "${state}/${name}/profile.txt"
        ]
        ++ server.extraArgs;
      }
    );

  start =
    name: server:
    pkgs.writeShellScript "qwen4-${name}" ''
      set -eu
      # Card numbers follow the slots; a moved card must not get the other one's settings.
      card=$(${lib.getExe' config.hardware.nvidia.package.bin "nvidia-smi"} -i ${toString server.gpu} --query-gpu=name --format=csv,noheader)
      if [ "$card" != ${lib.escapeShellArg server.card} ]; then
        echo "card ${toString server.gpu} is $card, not ${server.card}" >&2
        exit 1
      fi
      STRATA_API_KEY=$(${pkgs.coreutils}/bin/tr -d '\r\n' < "$CREDENTIALS_DIRECTORY/api-key")
      if [ -z "$STRATA_API_KEY" ]; then
        echo "the API key is empty" >&2
        exit 1
      fi
      export STRATA_API_KEY
      exec >> ${logs}/${name}.log 2>&1
      exec ${polystrata}/bin/polystrata-server --engine strata \
        --config ${engineConfig name server} --host 127.0.0.1 --port ${toString server.port} --lazy
    '';

  # What both kinds of unit are locked down to.
  locked = {
    User = "qwen4";
    Group = "qwen4";
    UMask = "0027";
    StateDirectoryMode = "0750";
    NoNewPrivileges = true;
    CapabilityBoundingSet = "";
    LockPersonality = true;
    PrivateTmp = true;
    ProtectClock = true;
    ProtectControlGroups = true;
    ProtectHome = true;
    ProtectHostname = true;
    ProtectKernelLogs = true;
    ProtectKernelModules = true;
    ProtectKernelTunables = true;
    ProtectSystem = "strict";
    RestrictNamespaces = true;
    RestrictRealtime = true;
    RestrictSUIDSGID = true;
  };
in
{
  options.my.agents.qwen4 = {
    servers = lib.mkOption {
      default = { };
      description = "The Qwen4 servers, one per card. Each card's own module fills in its entry.";
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            enable = lib.mkOption {
              type = lib.types.bool;
              description = "Whether this card's server is on.";
            };
            card = lib.mkOption {
              type = lib.types.str;
              description = "The card's name as nvidia-smi prints it. The server won't start on another card.";
            };
            gpu = lib.mkOption {
              type = lib.types.ints.unsigned;
              description = "The card's number, in slot (PCI bus) order.";
            };
            port = lib.mkOption {
              type = lib.types.port;
              description = "Port on 127.0.0.1. Tailscale Serve uses the same port on the tailnet.";
            };
            context = lib.mkOption {
              type = lib.types.ints.positive;
              description = "The longest conversation, in tokens.";
            };
            idleUnload = lib.mkOption {
              type = lib.types.ints.unsigned;
              description = "Seconds without a request before the model leaves the card. 0 keeps it loaded.";
            };
            extraArgs = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              description = "More engine arguments for this card.";
            };
          };
        }
      );
    };
    seedDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "A folder that may already hold model.gguf and ngram-Q8_0.gguf, to copy instead of downloading.";
    };
  };

  config = lib.mkMerge [
    {
      # Tailnet only. Declared even when off, so network/tailscale turns the route off
      # (tailscaled keeps a route until it is turned off).
      my.network.tailscale.routes = lib.mkOrder 630 (
        lib.mapAttrsToList (_: server: {
          inherit (server) port;
          on = server.enable;
        }) cfg.servers
      );
    }
    (lib.mkIf (on != { }) {
      assertions = [
        {
          assertion = config.my.network.tailscale.enable && config.my.system.nvidia.enable;
          message = "agents/qwen4-3050 and agents/qwen4-1660 need network/tailscale and system/nvidia";
        }
      ];

      age.secrets.qwen4-api-key.file = ../../secrets/cassini-hub-polystrata.age;

      users.users.qwen4 = {
        isSystemUser = true;
        group = "qwen4";
        home = state;
      };
      users.groups.qwen4 = { };

      # Homepage cards (monitoring/homepage); the number keeps their place on the page.
      my.monitoring.homepage.cards.AI = lib.mkOrder 560 (
        lib.mapAttrsToList (
          name: server:
          hp.card "Qwen4 on the ${name}" {
            icon = hp.icon "brain";
            href = hp.serve server.port;
            description = "PolyStrata on this desktop, ${toString (server.context / 1024)}K context";
            siteMonitor = hp.local server.port "/health";
          }
        ) on
      );

      # Phone alert when one stops answering (monitoring/whats-running).
      my.monitoring.whats-running.checks = lib.mapAttrs' (
        name: server:
        lib.nameValuePair "Qwen4 on the ${name}" {
          url = "http://127.0.0.1:${toString server.port}/health";
          unit = "qwen4-${name}.service";
        }
      ) on;

      services.logrotate.settings.qwen4 = {
        files = "${logs}/*.log";
        su = "qwen4 qwen4";
        frequency = "weekly";
        rotate = 4;
        maxsize = "50M";
        copytruncate = true;
        missingok = true;
        notifempty = true;
      };

      systemd.timers.qwen4-files = {
        description = "Get Qwen4's model files if they are missing";
        wantedBy = [ "timers.target" ];
        timerConfig.OnActiveSec = "10s";
      };

      systemd.services = {
        qwen4-files = {
          description = "Get Qwen4's model files and check them";
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          serviceConfig = locked // {
            Type = "oneshot";
            ExecStart = lib.getExe getFiles;
            # Root, for this one line: the servers skip their start until the files are here.
            ExecStartPost = "+${config.systemd.package}/bin/systemctl --no-block start ${
              lib.concatMapStringsSep " " (name: "qwen4-${name}.service") (lib.attrNames on)
            }";
            StateDirectory = "qwen4 qwen4/models";
            BindReadOnlyPaths = lib.optional (cfg.seedDir != null) "-${cfg.seedDir}:${seed}";
            PrivateDevices = true;
            RestrictAddressFamilies = [
              "AF_INET"
              "AF_INET6"
              "AF_UNIX"
            ];
            CPUWeight = 20;
            IOWeight = 20;
            TimeoutStartSec = "infinity";
          };
        };
      }
      // lib.mapAttrs' (
        name: server:
        lib.nameValuePair "qwen4-${name}" {
          description = "Qwen4 on the ${server.card} (PolyStrata)";
          wantedBy = [ "multi-user.target" ];
          unitConfig.ConditionPathExists = ready;
          startLimitIntervalSec = 900;
          startLimitBurst = 5;
          environment = {
            CUDA_DEVICE_ORDER = "PCI_BUS_ID";
            HOME = "${state}/${name}";
          };
          serviceConfig = locked // {
            ExecStart = start name server;
            LoadCredential = "api-key:${config.age.secrets.qwen4-api-key.path}";
            StateDirectory = "qwen4 qwen4/${name}";
            LogsDirectory = "qwen4";
            LogsDirectoryMode = "0750";
            WorkingDirectory = "${state}/${name}";
            Restart = "on-failure";
            RestartSec = 15;
            # Only the NVIDIA devices, and no network beyond this computer.
            DevicePolicy = "closed";
            DeviceAllow = [
              "char-nvidia"
              "char-nvidiactl"
              "char-nvidia-caps"
              "char-nvidia-uvm"
            ];
            IPAddressDeny = "any";
            IPAddressAllow = "localhost";
            RestrictAddressFamilies = [
              "AF_INET"
              "AF_INET6"
              "AF_UNIX"
            ];
            # Everything else goes first: the Rust server, the desktop, downloads.
            CPUWeight = 20;
            MemoryMax = "17G";
            OOMScoreAdjust = 500;
          };
        }
      ) on;
    })
  ];
}
