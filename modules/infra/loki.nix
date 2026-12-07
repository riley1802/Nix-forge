# Loki: stores the desktop's logs so Grafana can search them. API on
# 127.0.0.1:3100; Fluent Bit (infra/fluent-bit) sends the journal here,
# and Grafana on this machine is the way to look at the logs. Since Dec 7
# 2026 Tailscale Serve also publishes the API on
# https://nixos.taile9f484.ts.net:3100 (tailnet only, no sign-in) for its
# Homepage card (network/tailscale.nix). Loki has no web page of its own.
# https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/services/monitoring/loki.nix
# https://grafana.com/docs/loki/latest/operations/storage/retention/
{ config, lib, ... }:
let
  cfg = config.my.infra.loki;
  dir = config.services.loki.dataDir;
in
{
  options.my.infra.loki.enable = lib.mkEnableOption "Loki, the store for the desktop's logs";

  config = lib.mkIf cfg.enable {
    services.loki = {
      enable = true;
      # The module checks this with `loki -verify-config` at build time.
      configuration = {
        # One user on one machine: no tenants.
        auth_enabled = false;
        server = {
          http_listen_address = "127.0.0.1";
          http_listen_port = 3100;
          grpc_listen_address = "127.0.0.1";
          grpc_listen_port = 9096;
          log_level = "warn";
        };
        # Single binary on local disk, no cluster: everything under dataDir
        # (/var/lib/loki on the root NVMe).
        common = {
          instance_addr = "127.0.0.1";
          path_prefix = dir;
          replication_factor = 1;
          ring.kvstore.store = "inmemory";
          storage.filesystem = {
            chunks_directory = "${dir}/chunks";
            rules_directory = "${dir}/rules";
          };
        };
        schema_config.configs = [
          {
            # Loki refuses any line dated before the first schema's start
            # ("no schema config found for time"), so this starts well before
            # the oldest journal line. Moved from 2026-12-01 on Dec 2 for the
            # one-time load of older days (since removed); Loki held nothing
            # before Dec 1, so no stored data changed.
            from = "2026-01-01";
            store = "tsdb";
            object_store = "filesystem";
            schema = "v13";
            # Retention needs a 24h index period.
            index = {
              prefix = "index_";
              period = "24h";
            };
          }
        ];
        # Riley's pick, Dec 2: keep one year (365 days), like Prometheus. Without
        # compactor retention Loki keeps logs forever. Estimated under 1 GB a
        # year from the journal's measured 4.6 to 17 MB of text a day.
        compactor = {
          retention_enabled = true;
          delete_request_store = "filesystem";
        };
        limits_config.retention_period = "8760h";
        # No usage reports sent to Grafana Labs.
        analytics.reporting_enabled = false;
      };
    };
  };
}
