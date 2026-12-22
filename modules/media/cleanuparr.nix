# Cleanuparr download cleanup. Web page on port 11011.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.media.cleanuparr;
  hp = config.my.monitoring.homepage.link;

  # nixpkgs does not package Cleanuparr. This is the official 2.10.12
  # linux-amd64 build. It is a self-contained .NET single file, so changing
  # its loader with patchelf shifts the bundle and the program will not start.
  # The FHS env gives it the usual /lib64 loader instead. wwwroot and
  # libe_sqlite3.so have to stay beside the binary, which they do in this zip.
  # https://github.com/Cleanuparr/Cleanuparr/releases/tag/v2.10.12
  # https://github.com/Cleanuparr/Cleanuparr/blob/v2.10.12/docs/docs/installation/detailed.mdx
  version = "2.10.12";
  unpacked = pkgs.fetchzip {
    url = "https://github.com/Cleanuparr/Cleanuparr/releases/download/v${version}/Cleanuparr-${version}-linux-amd64.zip";
    hash = "sha256-XOb4CNsqxTlceZiDRfClwxVaKo+7aZFdSxhUunix8/8=";
    stripRoot = true;
  };
  cleanuparr = pkgs.buildFHSEnv {
    name = "cleanuparr";

    targetPkgs = _pkgs: [
      pkgs.icu
      pkgs.openssl
      pkgs.stdenv.cc.cc.lib
      pkgs.zlib
    ];

    # ASP.NET uses the working directory as the content root. The UI is
    # wwwroot next to the binary, and that store path is read-only. The
    # database stays in CLEANUPARR_CONFIG_PATH.
    runScript = pkgs.writeShellScript "cleanuparr-start" ''
      cd ${unpacked}
      exec ${unpacked}/Cleanuparr "$@"
    '';

    meta = {
      description = "Download cleanup for Sonarr, Radarr, Lidarr, and qBittorrent";
      homepage = "https://github.com/Cleanuparr/Cleanuparr";
      license = lib.licenses.gpl3Only;
      mainProgram = "cleanuparr";
      platforms = [ "x86_64-linux" ];
      sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    };
  };
in
{
  options.my.media.cleanuparr.enable = lib.mkEnableOption "Cleanuparr";

  config = lib.mkMerge [
    {
      # Cleanuparr: tailnet only. Declared even when off, so network/tailscale turns the
      # route off (tailscaled keeps a route until it is turned off).
      my.network.tailscale.routes = lib.mkOrder 540 [
        {
          port = 11011;
          on = cfg.enable;
        }
      ];
    }
    (lib.mkIf cfg.enable {
      # Homepage card (monitoring/homepage); the number keeps its place on the page.
      my.monitoring.homepage.cards.Media = lib.mkOrder 600 [
        (hp.card "Cleanuparr" {
          icon = hp.icon "broom";
          href = hp.serve 11011;
          description = "Download cleanup";
          siteMonitor = hp.local 11011 "";
        })
      ];

      # Phone alert when this stops answering (monitoring/whats-running).
      my.monitoring.whats-running.checks.Cleanuparr = {
        url = "http://127.0.0.1:11011/";
        unit = "cleanuparr.service";
      };

      assertions = [
        {
          assertion = config.my.media.media.enable;
          message = "media/cleanuparr needs media/media (nixctl enable media/media)";
        }
      ];

      # The process listens on loopback. Chrome forces HTTPS for *.ts.net,
      # so Tailscale Serve terminates TLS on 11011 and proxies here.
      #
      # qBittorrent saves to /vault/media/downloads. Cleanuparr is in the
      # media group and sees that same path, so the download-directory
      # mapping in its client settings stays empty.
      # https://github.com/Cleanuparr/Cleanuparr/blob/v2.10.12/docs/docs/configuration/download-client/index.mdx
      users.users.cleanuparr = {
        isSystemUser = true;
        group = "cleanuparr";
        extraGroups = [ "media" ];
        home = "/var/lib/cleanuparr";
        createHome = true;
      };
      users.groups.cleanuparr = { };

      # The FHS wrapper enters with the service working directory. /etc is
      # private inside that wrapper, so the directory has to be /var/lib.
      # The package then changes into the store path that holds wwwroot.
      # homeMode 700 keeps the sqlite files, which hold API keys, private.
      systemd.tmpfiles.settings.cleanuparr."/var/lib/cleanuparr"."d" = {
        mode = "0700";
        user = "cleanuparr";
        group = "cleanuparr";
      };

      systemd.services.cleanuparr = {
        description = "Cleanuparr";
        after = [
          "network.target"
          "media-directories.service"
        ];
        wants = [ "media-directories.service" ];
        bindsTo = [ "media-directories.service" ];
        wantedBy = [ "multi-user.target" ];
        environment = {
          PORT = "11011";
          BIND_ADDRESS = "127.0.0.1";
          CLEANUPARR_CONFIG_PATH = "/var/lib/cleanuparr";
        };
        serviceConfig = {
          User = "cleanuparr";
          Group = "cleanuparr";
          WorkingDirectory = "/var/lib/cleanuparr";
          ExecStart = lib.getExe cleanuparr;
          Restart = "on-failure";
          RestartSec = "5s";
          UMask = "0002";
        };
      };

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
        11011 # Cleanuparr
      ];

      environment.systemPackages = [
        (pkgs.makeDesktopItem {
          name = "cleanuparr";
          desktopName = "Cleanuparr";
          comment = "Download cleanup for the arr stack";
          exec = "google-chrome-stable --app=http://127.0.0.1:11011";
          icon = "google-chrome";
          categories = [ "Network" ];
        })
      ];
    })
  ];
}
