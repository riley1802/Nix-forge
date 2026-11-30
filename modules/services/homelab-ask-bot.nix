# Discord DM helper for Ask My Homelab: outbound Discord, n8n loopback webhook, packages/homelab-ask-bot.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.homelab-ask-bot;
  credDir = "/home/${config.my.user}/.config/homelab-ask-bot";
in
{
  # Connects out to Discord (no open port, no Funnel), forwards DMs from one
  # Discord user to n8n's webhook on loopback, and replies with n8n's answer.
  # Source and build: packages/homelab-ask-bot (Rust, twilight).
  #
  # Secrets stay out of this repo. Three files in ~/.config/homelab-ask-bot/,
  # mode 600, one value each:
  #   discord-token     the bot token from the Discord Developer Portal
  #   allowed-user-id   Riley's own Discord user ID (only DMs from it are answered)
  #   ask-key           the shared key n8n's webhook checks (X-Ask-Key header)
  # systemd reads them with LoadCredential before the sandbox starts, so the
  # service itself never sees the home folder.
  # https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html#Credentials
  options.my.services.homelab-ask-bot.enable =
    lib.mkEnableOption "Discord DM helper for the Ask My Homelab n8n workflow";

  config = lib.mkIf cfg.enable {
    # On the PATH too, so `homelab-ask-bot --ask "question"` tests the n8n
    # half from a terminal without Discord.
    environment.systemPackages = [ pkgs.homelab-ask-bot ];

    systemd.services.homelab-ask-bot = {
      description = "Discord DM helper for the Ask My Homelab n8n workflow";
      wantedBy = [ "multi-user.target" ];
      after = [
        "network-online.target"
        "n8n.service"
      ];
      wants = [ "network-online.target" ];
      environment.ASK_WEBHOOK_URL = "http://127.0.0.1:5678/webhook/ask-homelab";
      serviceConfig = {
        ExecStart = lib.getExe pkgs.homelab-ask-bot;
        Restart = "always";
        RestartSec = 30;
        LoadCredential = [
          "discord-token:${credDir}/discord-token"
          "allowed-user-id:${credDir}/allowed-user-id"
          "ask-key:${credDir}/ask-key"
        ];

        # Sandbox: no files, no devices, no privileges, network only.
        DynamicUser = true;
        UMask = "0077";
        NoNewPrivileges = true;
        CapabilityBoundingSet = "";
        AmbientCapabilities = "";
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        PrivateUsers = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        ProtectClock = true;
        ProtectHostname = true;
        ProtectProc = "invisible";
        ProcSubset = "pid";
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        RemoveIPC = true;
        SystemCallArchitectures = "native";
        SystemCallFilter = [
          "@system-service"
          "~@privileged"
          "~@resources"
        ];
        MemoryMax = "256M";
        TasksMax = 64;
      };
    };
  };
}
