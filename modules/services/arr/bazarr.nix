# Bazarr subtitles. Web page on port 6767.
{ config, lib, ... }:
let
  cfg = config.my.services.arr.bazarr;
in
{
  options.my.services.arr.bazarr.enable = lib.mkEnableOption "Bazarr";

  config = lib.mkIf cfg.enable {
    # Phone alert when this stops answering (services/whats-running).
    my.services.whats-running.checks.Bazarr = {
      url = "http://127.0.0.1:6767/";
      unit = "bazarr.service";
    };

    assertions = [
      {
        assertion = config.my.services.arr.media.enable;
        message = "services/arr/bazarr needs services/arr/media (nixctl enable services/arr/media)";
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
