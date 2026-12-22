# SearXNG: a private search page and search API that asks many search
# engines at once and keeps no account or history.
# Riley's picks, Dec 8 2026 (overnight agent / brain-dump thread): research
# goes through local search services on this desktop, SearXNG for search and
# Crawl4AI for reading pages (services/crawl4ai.nix). It was removed earlier;
# his pick brings it back (docs/agents/nix-agent.md).
#
# - The stock NixOS module (services.searx) with pkgs.searxng, no container.
# - Listens on 127.0.0.1 only. Tailscale Serve gives HTTPS on the same port of
#   the tailnet name (modules/network/tailscale.nix), with no sign-in: the
#   tailnet is the lock, like FreshRSS. That is how Minty's agents reach it.
# - The Cassini hub reaches it on loopback (its unit allows localhost).
# - JSON answers are on (search.formats), so agents can call
#   /search?q=...&format=json. SearXNG only serves HTML unless JSON is listed.
# - The limiter (rate limiting for public servers) is off: it needs Valkey,
#   and this server is not public.
# - The secret key is made once on this desktop and kept out of git, in
#   /var/lib/searxng-secret/env (searxng-secret.service).
#
# https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/services/networking/searx.nix
# https://docs.searxng.org/admin/settings/settings_search.html
# https://docs.searxng.org/admin/settings/settings_server.html
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.searxng;
  secretDir = "/var/lib/searxng-secret";
  envFile = "${secretDir}/env";
in
{
  options.my.services.searxng = {
    enable = lib.mkEnableOption "SearXNG, the private search engine for agents and the browser";
    port = lib.mkOption {
      type = lib.types.port;
      default = 8888;
      description = "SearXNG's port on 127.0.0.1. Tailscale Serve uses the same port on the tailnet.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Phone alert when this stops answering (services/whats-running).
    my.services.whats-running.checks.SearXNG = {
      url = "http://127.0.0.1:8888/healthz";
      unit = "searx.service";
    };

    services.searx = {
      enable = true;
      package = pkgs.searxng;
      environmentFile = envFile;
      settings = {
        general.instance_name = "Homelab search";
        server = {
          bind_address = "127.0.0.1";
          inherit (cfg) port;
          base_url = "https://${config.my.tailnetHost}:${toString cfg.port}/";
          # Filled in from the env file by searx-init (envsubst).
          secret_key = "$SEARXNG_SECRET";
          limiter = false;
          public_instance = false;
          image_proxy = true;
        };
        search = {
          safe_search = 0;
          formats = [
            "html"
            "json"
          ];
        };
        ui.default_theme = "simple";
      };
    };

    systemd.services = {
      # Makes the secret key once. A later deploy keeps the same key.
      searxng-secret = {
        description = "Make SearXNG's secret key once";
        wantedBy = [ "searx-init.service" ];
        before = [ "searx-init.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          UMask = "0077";
        };
        script = ''
          set -eu
          install -d -m 0750 -o root -g searx ${secretDir}
          if [ ! -s ${envFile} ]; then
            printf 'SEARXNG_SECRET=%s\n' "$(${pkgs.openssl}/bin/openssl rand -hex 32)" > ${envFile}.new
            mv ${envFile}.new ${envFile}
          fi
          chown root:searx ${envFile}
          chmod 0440 ${envFile}
        '';
      };
      searx-init = {
        requires = [ "searxng-secret.service" ];
        after = [ "searxng-secret.service" ];
      };
      searx.serviceConfig = {
        Restart = "on-failure";
        RestartSec = 10;
      };
    };
  };
}
