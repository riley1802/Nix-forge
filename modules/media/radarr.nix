# Radarr movie library. Web page on port 7878.
{ config, lib, ... }:
let
  cfg = config.my.media.radarr;
  hp = config.my.monitoring.homepage.link;
in
{
  options.my.media.radarr.enable = lib.mkEnableOption "Radarr";

  config = lib.mkIf cfg.enable {
    # Homepage card (monitoring/homepage); the number keeps its place on the page.
    my.monitoring.homepage.cards.Media = lib.mkOrder 550 [
      (hp.card "Radarr" {
        icon = hp.icon "filmstrip";
        href = hp.plain hp.desktopIp 7878;
        description = "Movies";
        siteMonitor = hp.local 7878 "/ping";
      })
    ];

    # Phone alert when this stops answering (monitoring/whats-running).
    my.monitoring.whats-running.checks.Radarr = {
      url = "http://127.0.0.1:7878/ping";
      unit = "radarr.service";
    };

    assertions = [
      {
        assertion = config.my.media.media.enable;
        message = "media/radarr needs media/media (nixctl enable media/media)";
      }
    ];

    # Servarr accepts one bind address. "*" is what lets loopback (this
    # computer) and tailscale0 (the phone) reach the same process. The
    # firewall is what keeps every other interface closed.
    # https://wiki.servarr.com/radarr/settings#general
    services.radarr = {
      enable = true;
      openFirewall = false;
      group = "media";
      settings.server.bindaddress = "*";
    };

    # The module sets its own umask. 0002 lets the media group write new files.
    systemd.services.radarr.serviceConfig.UMask = lib.mkForce "0002";

    networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
      7878 # Radarr
    ];
  };
}
