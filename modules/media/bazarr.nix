# Bazarr subtitles. Web page on port 6767.
{ config, lib, ... }:
let
  cfg = config.my.media.bazarr;
in
{
  options.my.media.bazarr.enable = lib.mkEnableOption "Bazarr";

  config = lib.mkIf cfg.enable {
    # Phone alert when this stops answering (monitoring/whats-running).
    my.monitoring.whats-running.checks.Bazarr = {
      url = "http://127.0.0.1:6767/";
      unit = "bazarr.service";
    };

    assertions = [
      {
        assertion = config.my.media.media.enable;
        message = "media/bazarr needs media/media (nixctl enable media/media)";
      }
    ];

    services.bazarr = {
      enable = true;
      openFirewall = false;
      group = "media";
    };

    systemd.services.bazarr.serviceConfig.UMask = "0002";

    networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
      6767 # Bazarr
    ];
  };
}
