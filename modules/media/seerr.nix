# Seerr requests. Web page on port 5055.
{ config, lib, ... }:
let
  cfg = config.my.media.seerr;
in
{
  options.my.media.seerr.enable = lib.mkEnableOption "Seerr";

  config = lib.mkIf cfg.enable {
    # Phone alert when this stops answering (monitoring/whats-running).
    my.monitoring.whats-running.checks.Seerr = {
      url = "http://127.0.0.1:5055/";
      unit = "seerr.service";
    };

    # Jellyseerr's NixOS module was renamed to Seerr. The old name still works.
    services.seerr = {
      enable = true;
      openFirewall = false;
    };

    networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
      5055 # Seerr
    ];
  };
}
