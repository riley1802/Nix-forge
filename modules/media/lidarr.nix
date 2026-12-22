# Lidarr music library. Web page on port 8686.
{ config, lib, ... }:
let
  cfg = config.my.media.lidarr;
  hp = config.my.monitoring.homepage.link;
in
{
  options.my.media.lidarr.enable = lib.mkEnableOption "Lidarr";

  config = lib.mkIf cfg.enable {
    # Homepage card (monitoring/homepage); the number keeps its place on the page.
    my.monitoring.homepage.cards.Media = lib.mkOrder 560 [
      (hp.card "Lidarr" {
        icon = hp.icon "music-note";
        href = hp.plain hp.desktopIp 8686;
        description = "Music";
        siteMonitor = hp.local 8686 "/ping";
      })
    ];

    # Phone alert when this stops answering (monitoring/whats-running).
    my.monitoring.whats-running.checks.Lidarr = {
      url = "http://127.0.0.1:8686/ping";
      unit = "lidarr.service";
    };

    assertions = [
      {
        assertion = config.my.media.media.enable;
        message = "media/lidarr needs media/media (nixctl enable media/media)";
      }
    ];

    # Servarr accepts one bind address. "*" is what lets loopback (this
    # computer) and tailscale0 (the phone) reach the same process. The
    # firewall is what keeps every other interface closed.
    # https://wiki.servarr.com/lidarr/settings#general
    services.lidarr = {
      enable = true;
      openFirewall = false;
      group = "media";
      settings.server.bindaddress = "*";
    };

    systemd.services.lidarr.serviceConfig.UMask = "0002";
    # The package is a pinned tarball. An in-app update would not replace
    # the store path, so Servarr must treat updates as external.
    # https://wiki.servarr.com/lidarr/settings#updates
    systemd.services.lidarr.environment.LIDARR__UPDATE__MECHANISM = "external";

    networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
      8686 # Lidarr
    ];
  };
}
