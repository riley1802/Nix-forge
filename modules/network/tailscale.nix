# Tailscale, and one writer for every HTTPS route on the tailnet.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.network.tailscale;
  # One list, so the serve lines, the serve-off lines, and the status
  # check cannot drift. Each module adds its own route (routes option) with
  # lib.mkOrder, so the order stays put. A route with `on = false` is one this
  # machine used to publish: tailscaled keeps it until `serve off`. `target`
  # is the local port when it differs from the tailnet port.
  # Retired serve ports: 19999 Netdata, 7575 homarr, 8081–8082 llama.cpp,
  # 8084–8085 breeze-tts, 8087 kokoro, 8088 open-webui, 8083 Spark, 4310 Nod,
  # 8100–8101 OpenHands, 3001 Uptime Kuma, 3000 Grafana, 9443 Portainer,
  # 9090 Prometheus, 3100 Loki, 8443 Cassini hub, 8086 and 8110 Cassini's
  # embeddings and re-ranker, 8112–8113 MiniCPM-OCR — modules removed.
  inherit (cfg) routes;
  # Nothing on this machine is public. Until Dec 2026 Funnel published one file
  # of the Cassini app's on 443; tailscaled keeps a Funnel route until it is
  # turned off, so tailscale-funnel makes sure it is.
  funnelPort = 443;
  active = builtins.filter (route: route.on) routes;
  retiredPortsExplicit = [
    19999
    7575
    8081
    8082
    8084
    8085
    8087
    8088
    8083
    4310
    8100
    8101
    3001
    3000
    9443
    9090
    3100
    8443
    8086
    8110
    8112
    8113
  ];
  retired =
    retiredPortsExplicit ++ map (route: route.port) (builtins.filter (route: !route.on) routes);
  serveOn = lib.concatMapStrings (route: ''
    "$ts" serve --bg --yes --https=${toString route.port} http://127.0.0.1:${
      toString (if route.target != null then route.target else route.port)
    }
  '') active;
  serveOff = lib.concatMapStrings (port: ''
    if "$ts" serve status | ${pkgs.gnugrep}/bin/grep -q ':${toString port}'; then
      "$ts" serve --https=${toString port} --yes off
    fi
  '') retired;
  activePorts = lib.concatMapStringsSep " " (route: toString route.port) active;
in
{
  options.my.network.tailscale = {
    enable = lib.mkEnableOption "Tailscale";
    routes = lib.mkOption {
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            port = lib.mkOption {
              type = lib.types.port;
              description = "HTTPS port on the tailnet.";
            };
            target = lib.mkOption {
              type = lib.types.nullOr lib.types.port;
              default = null;
              description = "Local port on 127.0.0.1, when it differs from the tailnet port.";
            };
            on = lib.mkOption {
              type = lib.types.bool;
              description = "Whether the route is published. Off routes are turned off in tailscaled.";
            };
          };
        }
      );
      default = [ ];
      description = ''
        Tailnet HTTPS routes (Tailscale Serve). Each module adds its own, outside
        its mkIf, with on = cfg.enable and lib.mkOrder N:
        my.network.tailscale.routes = lib.mkOrder 610 [ { port = 11235; on = cfg.enable; } ];
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    services.tailscale = {
      enable = true;
      # dnsproxy (modules/network/dnsproxy.nix) is this machine's resolver.
      # --accept-dns=false keeps tailscaled from replacing it, even if DNS
      # is switched on in the admin console. MagicDNS still answers at
      # 100.100.100.100, which dnsproxy asks for the tailnet zone.
      # extraSetFlags, not extraUpFlags: the up flags only apply with an
      # auth key file, which this machine doesn't use.
      # https://tailscale.com/docs/reference/faq/dns-resolv-conf
      extraSetFlags = [ "--accept-dns=false" ];
    };

    # Concurrent `tailscale serve` calls raced on one config and dropped routes
    # at boot; a failed oneshot stayed failed. tailscaled restores the last
    # good serve config from its state file; this oneshot waits until the node
    # is up, applies active routes, and runs serve off for retired ports.
    # https://tailscale.com/kb/1242/tailscale-serve
    systemd.services.tailscale-serve = {
      description = "Tailscale HTTPS for local services";
      after = [
        "tailscaled.service"
        "network-online.target"
      ];
      wants = [
        "tailscaled.service"
        "network-online.target"
      ];
      wantedBy = [ "multi-user.target" ];
      # A few minutes of retries when the network is late. A normal boot
      # succeeds on the first attempt. tailscaled also restores the last
      # serve config from its own state.
      startLimitIntervalSec = 900;
      startLimitBurst = 6;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        Restart = "on-failure";
        RestartSec = "10s";
        TimeoutStartSec = 150;
        # Optional routes are their own statements. A Nix indented string
        # drops its opening newline, so appending one to the previous
        # command glues the two tailscale invocations into one line.
        ExecStart = pkgs.writeShellScript "tailscale-serve" ''
          set -euo pipefail
          ts=${pkgs.tailscale}/bin/tailscale
          jq=${pkgs.jq}/bin/jq
          sleep=${pkgs.coreutils}/bin/sleep
          deadline=$((SECONDS + 120))
          until "$ts" status --json | "$jq" -e '.BackendState == "Running"' >/dev/null; do
            if (( SECONDS >= deadline )); then
              echo "tailscaled is not connected yet" >&2
              exit 1
            fi
            "$sleep" 2
          done
          ${serveOn}
          # `off` errors once that handler is already gone, so check first.
          ${serveOff}
          status=$("$ts" serve status)
          for port in ${activePorts}; do
            printf '%s\n' "$status" | ${pkgs.gnugrep}/bin/grep -q ":$port" || {
              echo "missing Tailscale serve route for port $port" >&2
              exit 1
            }
          done
        '';
      };
    };

    # Its own unit, after tailscale-serve, so a problem here leaves the tailnet
    # routes as they are. Fails if the port is still public afterwards.
    # https://tailscale.com/kb/1223/funnel
    systemd.services.tailscale-funnel = {
      description = "Tailscale Funnel off: port 443 is not on the public internet";
      after = [ "tailscale-serve.service" ];
      requires = [ "tailscale-serve.service" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        TimeoutStartSec = 90;
        ExecStart = pkgs.writeShellScript "tailscale-funnel" ''
          set -euo pipefail
          ts=${pkgs.tailscale}/bin/tailscale
          jq=${pkgs.jq}/bin/jq
          funneled() {
            "$ts" serve status --json \
              | "$jq" -e '(.AllowFunnel // {}) | to_entries | any((.key | endswith(":${toString funnelPort}")) and .value)' >/dev/null
          }
          if funneled; then
            "$ts" funnel --https=${toString funnelPort} off
          fi
          if funneled; then
            echo "Funnel is still on for port ${toString funnelPort}" >&2
            exit 1
          fi
        '';
      };
    };
  };
}
