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
  # check cannot drift. A route with `on = false` is one this machine
  # used to publish. tailscaled keeps it until `serve off`. `target` is the
  # local port when it differs from the tailnet port.
  # Retired serve ports: 19999 Netdata, 7575 homarr, 8081–8082 llama.cpp,
  # 8084–8085 breeze-tts, 8087 kokoro, 8088 open-webui — modules removed.
  routes = [
    {
      port = 2283;
      on = config.my.services.immich.enable;
    }
    {
      port = 5678;
      on = config.my.services.n8n.enable;
    }
    {
      port = 2586;
      on = config.my.services.ntfy.enable;
    }
    {
      port = 3001;
      on = config.my.services.uptime-kuma.enable;
    }
    {
      port = 8083;
      on = config.my.services.spark.enable;
    }
    {
      port = 11011;
      on = config.my.services.arr.cleanuparr.enable;
    }
    {
      port = 3000;
      on = config.my.infra.grafana.enable;
    }
    # Vaultwarden: tailnet only (services/vaultwarden.nix).
    {
      port = 8222;
      on = config.my.services.vaultwarden.enable;
    }
    # FreshRSS: tailnet only, no sign-in (services/freshrss.nix).
    {
      port = 8095;
      on = config.my.services.freshrss.enable;
    }
    # Portainer: tailnet only; it holds the Podman socket (infra/portainer.nix).
    {
      port = 9443;
      target = 9000;
      on = config.my.infra.portainer.enable;
    }
    # Cassini hub: tailnet only, sign-in required (jarvis-hub.nix).
    {
      port = 8443;
      target = 8093;
      on = config.my.services.jarvis-hub.enable;
    }
    # Nod: tailnet only, token sign-in (services/nod.nix).
    {
      port = 4310;
      on = config.my.services.nod.enable;
    }
    # Homepage: tailnet only, no sign-in (services/homepage.nix).
    {
      port = 3010;
      on = config.my.services.homepage.enable;
    }
    # Prometheus and Loki: tailnet only, no sign-in, for Homepage links
    # (Riley's pick, Dec 7 2026). Grafana stays the way to read the data.
    {
      port = 9090;
      on = config.my.infra.prometheus.enable;
    }
    {
      port = 3100;
      on = config.my.infra.loki.enable;
    }
    # SearXNG: tailnet only, no sign-in (services/searxng.nix).
    {
      port = 8888;
      on = config.my.services.searxng.enable;
    }
    # Cassini knowledge: Harrier embeddings and Qwen3 reranker, CPU only
    # (services/cassini-knowledge.nix).
    {
      port = 8086;
      on = config.my.services.cassini-knowledge.enable;
    }
    {
      port = 8110;
      on = config.my.services.cassini-knowledge.enable;
    }
    # Crawl4AI: tailnet only, token sign-in (services/crawl4ai.nix).
    {
      port = 11235;
      on = config.my.services.crawl4ai.enable;
    }
    # OpenHands, day and night: tailnet only, key sign-in (services/openhands).
    {
      port = config.my.services.openhands.day.port;
      on = config.my.services.openhands.enable;
    }
    {
      port = config.my.services.openhands.night.port;
      on = config.my.services.openhands.enable;
    }
    # Desktop node exporter and journal gateway: tailnet only, no sign-in,
    # read-only (services/status-pages.nix); Homepage cards, like Minty's.
    {
      port = 9100;
      on = config.my.services.status-pages.enable;
    }
    {
      port = 19531;
      on = config.my.services.status-pages.enable;
    }
    # What's running: tailnet only, no sign-in, read-only
    # (services/whats-running).
    {
      port = 8098;
      on = config.my.services.whats-running.enable;
    }
    # MiniCPM-OCR recognition (llama-server) and parse API (services/minicpm-ocr).
    {
      port = config.my.services.minicpm-ocr.port;
      on = config.my.services.minicpm-ocr.enable;
    }
    {
      port = config.my.services.minicpm-ocr.parsePort;
      on = config.my.services.minicpm-ocr.enable;
    }
  ];
  # The one public route: Funnel on 443 serves only Cassini's passkey file
  # (assetlinks.py on 127.0.0.1, port hub.passkey.filePort), and only once
  # the app's signing key is set. Before going public, tailscale-funnel checks
  # that the port really serves that file for the app; anything else there
  # (on Dec 2 2026 it was nixctl-bridge) turns Funnel off instead. Funnel also
  # needs the "funnel" attribute for this machine in the tailnet policy.
  hub = config.my.services.jarvis-hub;
  funnelOn = hub.enable && hub.passkey.rpId != "" && hub.passkey.appCertSha256 != [ ];
  funnelPort = 443;
  funnelTarget = hub.passkey.filePort;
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
  ];
  retired =
    retiredPortsExplicit ++ map (route: route.port) (builtins.filter (route: !route.on) routes);
  serveOn = lib.concatMapStrings (route: ''
    "$ts" serve --bg --yes --https=${toString route.port} http://127.0.0.1:${
      toString (route.target or route.port)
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
  options.my.network.tailscale.enable = lib.mkEnableOption "Tailscale";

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

    # Its own unit, after tailscale-serve, so a Funnel that isn't allowed yet
    # fails here alone and leaves the tailnet routes as they are.
    # https://tailscale.com/kb/1223/funnel
    systemd.services.tailscale-funnel = {
      description = "Tailscale Funnel: only Cassini's passkey file on the public internet";
      after = [ "tailscale-serve.service" ] ++ lib.optional funnelOn "cassini-assetlinks.service";
      requires = [ "tailscale-serve.service" ];
      wants = lib.optional funnelOn "cassini-assetlinks.service";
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
          ${
            if funnelOn then
              ''
                # Publish only Cassini's passkey file: check the port serves it
                # for this app (a few tries, the service may still be starting).
                # Anything else on the port stays private and this unit fails.
                serves_file() {
                  ${pkgs.curl}/bin/curl -fsS --max-time 3 http://127.0.0.1:${toString funnelTarget}/.well-known/assetlinks.json \
                    | "$jq" -e --arg app ${lib.escapeShellArg hub.passkey.appId} 'any(.[]; .target.package_name == $app)' >/dev/null
                }
                ok=
                for _ in 1 2 3 4 5 6 7 8 9 10; do
                  if serves_file; then ok=1; break; fi
                  ${pkgs.coreutils}/bin/sleep 2
                done
                if [ -z "$ok" ]; then
                  if funneled; then
                    "$ts" funnel --https=${toString funnelPort} off
                  fi
                  echo "127.0.0.1:${toString funnelTarget} does not serve Cassini's passkey file; Funnel stays off" >&2
                  exit 1
                fi
                # Without the policy's funnel attribute, `tailscale funnel` prints
                # an approval link and waits; the timeout turns that into a
                # plain failure.
                if ! ${pkgs.coreutils}/bin/timeout 30 "$ts" funnel --bg --yes --https=${toString funnelPort} http://127.0.0.1:${toString funnelTarget}; then
                  echo "Funnel isn't allowed for this machine yet: add Funnel to the tailnet policy in the Tailscale admin console" >&2
                  exit 1
                fi
                funneled || { echo "Funnel on port ${toString funnelPort} is not on" >&2; exit 1; }
              ''
            else
              ''
                # Off: make sure nothing of this machine is public.
                if funneled; then
                  "$ts" funnel --https=${toString funnelPort} off
                fi
              ''
          }
        '';
      };
    };
  };
}
