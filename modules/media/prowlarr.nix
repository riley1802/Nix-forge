# Prowlarr indexer manager. Web page on port 9696.
{ config, lib, ... }:
let
  cfg = config.my.media.prowlarr;
  hp = config.my.monitoring.homepage.link;
in
{
  options.my.media.prowlarr.enable = lib.mkEnableOption "Prowlarr";

  config = lib.mkIf cfg.enable {
    # Homepage card (monitoring/homepage); the number keeps its place on the page.
    my.monitoring.homepage.cards.Media = lib.mkOrder 580 [
      (hp.card "Prowlarr" {
        icon = hp.icon "text-box-search-outline";
        href = hp.plain hp.desktopIp 9696;
        description = "Indexers";
        siteMonitor = hp.local 9696 "/ping";
      })
    ];

    # Phone alert when this stops answering (monitoring/whats-running).
    my.monitoring.whats-running.checks.Prowlarr = {
      url = "http://127.0.0.1:9696/ping";
      unit = "prowlarr.service";
    };

    assertions = [
      {
        assertion = config.my.network.pia.enable;
        message = "media/prowlarr needs network/pia (nixctl enable network/pia)";
      }
    ];

    # Servarr accepts one bind address. "*" is what lets loopback (this
    # computer) and tailscale0 (the phone) reach the same process. The
    # firewall is what keeps every other interface closed. network/pia.nix
    # limits the process to lo, pia, and tailscale0.
    # https://wiki.servarr.com/prowlarr/settings#general
    services.prowlarr = {
      enable = true;
      openFirewall = false;
      settings.server.bindaddress = "*";
    };

    # Web UI only. Lookups still leave through the VPN.
    networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
      9696 # Prowlarr
    ];
  };
}
