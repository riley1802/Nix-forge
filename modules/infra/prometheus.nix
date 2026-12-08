# Prometheus: stores the desktop's machine stats for Grafana. Web page and API
# on 127.0.0.1:9090; Grafana reads it from there. Since Dec 7 2026 Tailscale
# Serve also publishes it on https://nixos.taile9f484.ts.net:9090 (tailnet
# only, no sign-in) for its Homepage card (network/tailscale.nix).
# https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/services/monitoring/prometheus/default.nix
# https://prometheus.io/docs/prometheus/latest/storage/
{ config, lib, ... }:
let
  cfg = config.my.infra.prometheus;
  node = config.services.prometheus.exporters.node;
in
{
  options.my.infra.prometheus.enable = lib.mkEnableOption "Prometheus, the store for machine stats";

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        # The node exporter lives in services/status-pages (n8n reads it too).
        assertion = node.enable;
        message = "infra/prometheus needs the node exporter from services/status-pages (nixctl enable services/status-pages)";
      }
    ];

    services.prometheus = {
      enable = true;
      # Loopback; the tailnet reaches it only through Tailscale Serve. Grafana
      # on this machine is still the way to look at the data.
      listenAddress = "127.0.0.1";
      port = 9090;
      # Riley's pick, Dec 2: keep one year. Data lives under /var/lib/prometheus2
      # on the root NVMe. Estimated around 8 GB a year; measured after deploy.
      retentionTime = "1y";
      globalConfig.scrape_interval = "15s";
      scrapeConfigs = [
        {
          job_name = "node";
          static_configs = [
            {
              targets = [ "127.0.0.1:${toString node.port}" ];
              labels.instance = "desktop";
            }
          ];
        }
        {
          # Prometheus's own numbers, such as how many samples it takes in a
          # second, which is how the real disk use per year gets measured.
          job_name = "prometheus";
          static_configs = [
            {
              targets = [ "127.0.0.1:9090" ];
              labels.instance = "desktop";
            }
          ];
        }
      ];
    };
  };
}
