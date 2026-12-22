# Prowlarr indexer manager. Web page on port 9696.
{ config, lib, ... }:
let
  cfg = config.my.media.prowlarr;
in
{
  options.my.media.prowlarr.enable = lib.mkEnableOption "Prowlarr";

  config = lib.mkIf cfg.enable {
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
