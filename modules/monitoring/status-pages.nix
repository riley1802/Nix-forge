# Read-only status pages for n8n on loopback ports 9100 (node exporter) and 19531 (journal gateway).
# Since Dec 7 2026 Tailscale Serve also publishes both on the tailnet
# (https://nixos.taile9f484.ts.net:9100 and :19531, no sign-in) for their
# Homepage cards, like Minty's (network/tailscale.nix).
{ config, lib, ... }:
let
  cfg = config.my.monitoring.status-pages;
  hp = config.my.monitoring.homepage.link;
in
{
  options.my.monitoring.status-pages.enable = lib.mkEnableOption "read-only status pages for n8n";

  config = lib.mkMerge [
    {
      # Node exporter and journal gateway: tailnet only, no sign-in, read-only; Homepage cards, like Minty's. Declared even when off, so network/tailscale turns the
      # route off (tailscaled keeps a route until it is turned off).
      my.network.tailscale.routes = lib.mkOrder 620 [
        {
          port = 9100;
          on = cfg.enable;
        }
        {
          port = 19531;
          on = cfg.enable;
        }
      ];
    }
    (lib.mkIf cfg.enable {
      # Homepage card (monitoring/homepage); the number keeps its place on the page.
      my.monitoring.homepage.cards.Infra = lib.mkOrder 600 [
        (hp.card "Desktop metrics" {
          icon = hp.icon "gauge";
          href = "${hp.serve 9100}/metrics";
          description = "Node exporter on the desktop";
          siteMonitor = hp.local 9100 "/metrics";
        })
        (hp.card "Desktop journal" {
          icon = hp.icon "text-box-outline";
          href = "${hp.serve 19531}/browse";
          description = "Journal gateway on the desktop";
          siteMonitor = hp.local 19531 "/browse";
        })
      ];

      # node exporter: disk usage, failed systemd services, and the NixOS build id,
      #   on http://127.0.0.1:9100/metrics.
      # journal gateway: recent log lines per service, on http://127.0.0.1:19531.
      # Both listen on loopback; n8n reads them there, and the tailnet reaches
      # them only through Tailscale Serve. Neither can change anything on the
      # system, but the journal shows every log line.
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
      # The module listens on every address. Loopback, with Serve in front.
      systemd.sockets.systemd-journal-gatewayd.listenStreams = lib.mkForce [
        ""
        "127.0.0.1:19531"
      ];
    })
  ];
}
