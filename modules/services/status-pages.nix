# Read-only status pages for n8n on loopback ports 9100 (node exporter) and 19531 (journal gateway).
{ config, lib, ... }:
let
  cfg = config.my.services.status-pages;
in
{
  options.my.services.status-pages.enable = lib.mkEnableOption "read-only status pages for n8n";

  config = lib.mkIf cfg.enable {
    # node exporter: disk usage, failed systemd services, and the NixOS build id,
    #   on http://127.0.0.1:9100/metrics.
    # journal gateway: recent log lines per service, on http://127.0.0.1:19531.
    # Both listen on loopback only, so only programs on this computer (n8n) can
    # read them. Neither can change anything on the system.
    # https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/services/monitoring/prometheus/exporters/node.nix
    # https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/system/boot/systemd/journald-gateway.nix
    services.prometheus.exporters.node = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = 9100;
      openFirewall = false;
      # Adds node_systemd_unit_state, which is how the workflows see failed services.
      enabledCollectors = [ "systemd" ];
    };

    services.journald.gateway = {
      enable = true;
      port = 19531;
    };
    # The module listens on every address. Loopback is enough for n8n.
    systemd.sockets.systemd-journal-gatewayd.listenStreams = lib.mkForce [
      ""
      "127.0.0.1:19531"
    ];
  };
}
