# Grafana: dashboards for the desktop's stats. Listens on 127.0.0.1:3000;
# Tailscale Serve puts HTTPS in front of it on the same port (Riley's pick,
# Dec 2), so it opens from every device on the tailnet.
# Sign-in: Grafana's own admin account, created on first start as admin/admin.
# Riley changes that password in the browser right after the first deploy
# (his pick, Dec 2). The password is not in Nix.
# Secret key: agenix secret secrets/grafana-secret-key.age (his pick, Dec 2).
# Dashboard: Node Exporter Full (grafana.com 1860, Apache-2.0), pinned copy of
# github.com/rfmoz/grafana-dashboards at b07d8a9, prometheus/node-exporter-full.json
# (his pick, Dec 2). To update: replace the JSON file from a newer commit.
# https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/services/monitoring/grafana.nix
# https://grafana.com/docs/grafana/latest/setup-grafana/configure-grafana/
{ config, lib, ... }:
let
  cfg = config.my.infra.grafana;
  prometheus = config.services.prometheus;
in
{
  options.my.infra.grafana.enable = lib.mkEnableOption "Grafana, the dashboards for machine stats";

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.infra.prometheus.enable;
        message = "infra/grafana needs Prometheus (nixctl enable infra/prometheus)";
      }
      {
        assertion = config.my.network.tailscale.enable;
        message = "infra/grafana needs network/tailscale (nixctl enable network/tailscale)";
      }
    ];

    # Readable only by the grafana user; Grafana reads it through its file
    # provider, so the key never lands in the Nix store.
    age.secrets.grafana-secret-key = {
      file = ../../secrets/grafana-secret-key.age;
      owner = "grafana";
      group = "grafana";
      mode = "0400";
    };

    services.grafana = {
      enable = true;
      settings = {
        server = {
          http_addr = "127.0.0.1";
          http_port = 3000;
          domain = config.my.tailnetHost;
          # Links and redirects Grafana builds point at the Serve address.
          root_url = "https://${config.my.tailnetHost}:3000/";
        };
        security = {
          secret_key = "$__file{${config.age.secrets.grafana-secret-key.path}}";
        };
      };

      # Prometheus is the one data source; it runs on this machine.
      # Dashboards come from grafana-dashboards/ in this repo and are
      # read-only in Grafana; changes go through a pull request.
      provision = {
        enable = true;
        dashboards.settings = {
          apiVersion = 1;
          providers = [
            {
              name = "nix-forge";
              type = "file";
              disableDeletion = true;
              allowUiUpdates = false;
              options.path = ./grafana-dashboards;
            }
          ];
        };
        datasources.settings = {
          apiVersion = 1;
          datasources = [
            {
              name = "Prometheus";
              type = "prometheus";
              uid = "prometheus";
              access = "proxy";
              url = "http://127.0.0.1:${toString prometheus.port}";
              isDefault = true;
              editable = false;
            }
          ]
          ++ lib.optional config.my.infra.loki.enable {
            name = "Loki";
            type = "loki";
            uid = "loki";
            access = "proxy";
            url = "http://127.0.0.1:${toString config.services.loki.configuration.server.http_listen_port}";
            editable = false;
          };
        };
      };
    };

    systemd.services.grafana.restartTriggers = [ config.age.secrets.grafana-secret-key.file ];

    # Serve listens on the tailnet address; open 3000 on tailscale0 only.
    networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
      3000 # Grafana through Tailscale Serve
    ];
  };
}
