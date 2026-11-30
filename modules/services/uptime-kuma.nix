# Uptime Kuma: uptime monitoring and status pages. Web UI on port 3001.
{ config, lib, ... }:
let
  cfg = config.my.services.uptime-kuma;
in
{
  options.my.services.uptime-kuma.enable = lib.mkEnableOption "Uptime Kuma";

  config = lib.mkIf cfg.enable {
    # Stock module; data under /var/lib/uptime-kuma. If an older custom module
    # stored kuma.db elsewhere, copy it into that directory before apply.
    # https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/services/monitoring/uptime-kuma.nix
    services.uptime-kuma.enable = true;

    # Process listens on 127.0.0.1 (module default). Open 3001 on the tailnet
    # interface only; Tailscale Serve proxies HTTPS from the MagicDNS name.
    networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
      3001 # Uptime Kuma
    ];
  };
}
