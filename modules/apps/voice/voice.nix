# Ears, brain and voice for the Echo Dot, through Home Assistant. Riley's
# picks, Dec 31 2026: Moonshine, this desktop's Qwen4, and Piper.
#
# - Everything runs on this desktop: no sound and no words leave it. Speech
#   runs on the processor only; Qwen4 stays on its own graphics card.
# - Ears: a small Wyoming server of our own round Moonshine's official library
#   (moonshine_server.py). The ready-made one by marco-taylor is a container
#   with an older library and was tested only in German.
# - Brain: Home Assistant's own llama.cpp connector, through a small bridge
#   (qwen4_bridge.py) that holds Qwen4's key and turns its thinking off for
#   these questions only. Qwen4 itself isn't changed or restarted. The cost:
#   any program on this desktop can ask Qwen4 through the bridge without a key.
# - Voice: the stock Piper module, with one voice pinned. Piper may reach the
#   internet, so another voice can be tried from Home Assistant's own menu.
# - None of the three has a sign-in, so all of them listen on 127.0.0.1 only.
# - home_assistant/ adds the three to Home Assistant once, and leaves every
#   later choice on its page alone.
# - Nothing said is logged: the journal is readable on the tailnet.
# Guide: docs/guides/voice.md
#
# https://github.com/moonshine-ai/moonshine
# https://github.com/OHF-Voice/wyoming-piper
# https://www.home-assistant.io/integrations/llama_cpp/
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.apps.voice;
  qwen4 = config.my.agents.qwen4.servers."3050";
  ears = 10300;
  voice = 10200;
  brain = 8092;
  ryan = pkgs.callPackage ../../../packages/piper-voice-ryan.nix { };
  model = pkgs.callPackage ../../../packages/moonshine-model.nix { };
  python = pkgs.python3.withPackages (ps: [
    ps.aiohttp
    ps.wyoming
    (pkgs.callPackage ../../../packages/moonshine-voice.nix { })
  ]);

  # No files of its own, no devices, and no network beyond this computer.
  locked = {
    DynamicUser = true;
    CapabilityBoundingSet = "";
    DevicePolicy = "closed";
    IPAddressAllow = "localhost";
    IPAddressDeny = "any";
    LockPersonality = true;
    NoNewPrivileges = true;
    PrivateDevices = true;
    PrivateUsers = true;
    ProcSubset = "all"; # onnxruntime reads cpuinfo
    ProtectClock = true;
    ProtectControlGroups = true;
    ProtectHome = true;
    ProtectHostname = true;
    ProtectKernelLogs = true;
    ProtectKernelModules = true;
    ProtectKernelTunables = true;
    ProtectProc = "invisible";
    RestrictAddressFamilies = [
      "AF_INET"
      "AF_UNIX"
    ];
    RestrictNamespaces = true;
    RestrictRealtime = true;
    SystemCallArchitectures = "native";
    SystemCallFilter = [
      "@system-service"
      "~@privileged"
    ];
    UMask = "0077";
    Restart = "on-failure";
    RestartSec = 5;
  };
in
{
  options.my.apps.voice.enable =
    lib.mkEnableOption "speech for Home Assistant: Moonshine, Qwen4 and Piper";

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.apps.home-assistant.enable && config.my.agents.qwen4-3050.enable;
        message = "apps/voice needs apps/home-assistant and agents/qwen4-3050";
      }
    ];

    systemd.services = {
      moonshine = {
        description = "Moonshine speech-to-text";
        wantedBy = [ "multi-user.target" ];
        serviceConfig = locked // {
          ExecStart = "${python}/bin/python ${./moonshine_server.py} --model ${model} --uri tcp://127.0.0.1:${toString ears}";
          MemoryMax = "3G";
        };
      };

      qwen4-bridge = {
        description = "Qwen4 without thinking, for the voice assistant";
        wantedBy = [ "multi-user.target" ];
        serviceConfig = locked // {
          ExecStart = "${python}/bin/python ${./qwen4_bridge.py} --port ${toString brain} --target http://127.0.0.1:${toString qwen4.port}";
          LoadCredential = "api-key:${config.age.secrets.qwen4-api-key.path}";
          MemoryMax = "512M";
        };
      };

      wyoming-piper-ryan.serviceConfig.MemoryMax = "3G";

      # Not a requirement: Home Assistant runs fine without them.
      home-assistant.after = [
        "moonshine.service"
        "qwen4-bridge.service"
        "wyoming-piper-ryan.service"
      ];
    };

    services = {
      wyoming.piper.servers.ryan = {
        enable = true;
        inherit (ryan) voice;
        uri = "tcp://127.0.0.1:${toString voice}";
        # Home Assistant is told where it is; nothing is announced on the network.
        zeroconf.enable = false;
        extraArgs = [
          "--data-dir"
          "${ryan}"
        ];
      };

      home-assistant = {
        extraComponents = [ "llama_cpp" ];
        customComponents = [
          (pkgs.buildHomeAssistantComponent {
            owner = "riley1802";
            domain = "voice_setup";
            version = "1.0.0";
            src = ./home_assistant;
          })
        ];
        config.voice_setup = {
          stt_port = ears;
          tts_port = voice;
          tts_voice = ryan.voice;
          tts_language = "en_US";
          llm_url = "http://127.0.0.1:${toString brain}/v1";
          llm_model = "qwen4-35b-a3b-ista-iq2s";
          prompt = ''
            You are a voice assistant for Home Assistant.
            Answer questions about the world truthfully. Say so if you don't know.
            Your answer is spoken aloud: one or two short sentences in plain words, with no lists, symbols or links.
          '';
        };
      };
    };

    environment.systemPackages = [
      (pkgs.writeShellScriptBin "voice-check" ''
        exec ${python}/bin/python ${./voice_check.py} "$@"
      '')
    ];

    # Phone alert when one stops answering (monitoring/whats-running).
    my.monitoring.whats-running.checks."Voice assistant's way to Qwen4" = {
      url = "http://127.0.0.1:${toString brain}/health";
      unit = "qwen4-bridge.service";
    };
  };
}
