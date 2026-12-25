# SearXNG: a private search page and search API that asks many search
# engines at once and keeps no account or history.
# Riley's picks, Dec 8 2026 (overnight agent / brain-dump thread): research
# goes through local search services on this desktop, SearXNG for search and
# Crawl4AI for reading pages (agents/crawl4ai.nix). It was removed earlier;
# his pick brings it back (docs/agents/nix-agent.md).
#
# - The stock NixOS module (services.searx) with pkgs.searxng, no container.
# - Listens on 127.0.0.1 only. Tailscale Serve gives HTTPS on the same port of
#   the tailnet name (modules/network/tailscale.nix), with no sign-in: the
#   tailnet is the lock, like FreshRSS. That is how Minty's agents reach it.
# - JSON answers are on (search.formats), so agents can call
#   /search?q=...&format=json. SearXNG only serves HTML unless JSON is listed.
# - The limiter (rate limiting for public servers) is off: it needs Valkey,
#   and this server is not public.
# - The secret key is made once on this desktop and kept out of git, in
#   /var/lib/searxng-secret/env (searxng-secret.service).
# - Engines (Dec 24 2026, tested one by one and 60 searches in a row from this
#   desktop, docs/guides/searxng.md, Tested): SearXNG's defaults left only
#   DuckDuckGo, Brave and Startpage for web results, and those refuse this
#   desktop's IP (CAPTCHA, 429, "access denied"; a real Chrome gets the same).
#   So the engines that answer from here are turned on, and the ones that
#   always fail from here are turned off so searches don't wait on them. The
#   package is a newer SearXNG than nixos-26.05's (system/overlays.nix).
# - contact_url: Wikipedia and Wikidata refuse to load without one (Wikimedia
#   wants a contact in the User-Agent). It's this public repo, not an email.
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
  cfg = config.my.agents.searxng;
  hp = config.my.monitoring.homepage.link;
  secretDir = "/var/lib/searxng-secret";
  envFile = "${secretDir}/env";

  # Off in SearXNG's defaults; each answered every test search from here.
  # Name = weight. SearXNG ranks a result by its place in each engine's list
  # times the engine's weight (default 1), so the big indexes count double and
  # the small ones half; at 1 the small ones put off-topic pages on top.
  # wiby and avalw also answered every search but were left out: their
  # results were mostly off topic (an old-web index and a blog host).
  enginesOn = {
    # web (general): big indexes
    bing = 2;
    yandex = 2;
    seznam = 2;
    naver = 1.5;
    keenable = 1.5;
    # web (general): small indexes
    mwmbl = 0.5;
    rawweb = 0.5;
    purili = 0.5;
    fynd = 0.5;
    encyclosearch = 0.5;
    # images
    artic = 1;
    flickr = 1;
    openverse = 1;
    unsplash = 1;
    pexels = 1;
    deviantart = 1;
  };
  # On in SearXNG's defaults, but they fail every search from this desktop:
  # the DuckDuckGo ones block this IP (CAPTCHA or timeout), plain Google gets
  # "access denied" after a few searches (google cse stays on and gives
  # Google's results), google scholar crashes, openairedatasets' API is gone
  # (HTTP 405). Brave, Startpage, Mojeek and Qwant web search block this IP
  # too; they are already off in the defaults.
  enginesOff = [
    "duckduckgo"
    "duckduckgo images"
    "duckduckgo news"
    "duckduckgo videos"
    "google"
    "google scholar"
    "openairedatasets"
  ];
in
{
  options.my.agents.searxng = {
    enable = lib.mkEnableOption "SearXNG, the private search engine for agents and the browser";
    port = lib.mkOption {
      type = lib.types.port;
      default = 8888;
      description = "SearXNG's port on 127.0.0.1. Tailscale Serve uses the same port on the tailnet.";
    };
  };

  config = lib.mkMerge [
    {
      # SearXNG: tailnet only, no sign-in. Declared even when off, so network/tailscale turns the
      # route off (tailscaled keeps a route until it is turned off).
      my.network.tailscale.routes = lib.mkOrder 590 [
        {
          port = 8888;
          on = cfg.enable;
        }
      ];
    }
    (lib.mkIf cfg.enable {
      # Homepage card (monitoring/homepage); the number keeps its place on the page.
      my.monitoring.homepage.cards.AI = lib.mkOrder 520 [
        (hp.card "SearXNG" {
          icon = hp.icon "magnify";
          href = hp.serve 8888;
          description = "Private search for agents and you";
          siteMonitor = hp.local 8888 "/healthz";
        })
      ];

      # Phone alert when this stops answering (monitoring/whats-running).
      my.monitoring.whats-running.checks.SearXNG = {
        url = "http://127.0.0.1:8888/healthz";
        unit = "searx.service";
      };

      services.searx = {
        enable = true;
        package = pkgs.searxng;
        environmentFile = envFile;
        settings = {
          general = {
            instance_name = "Homelab search";
            contact_url = "https://github.com/riley1802/Nix-forge";
          };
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
          # The default is 3 s; some of the small engines above need longer.
          outgoing = {
            request_timeout = 6.0;
            max_request_timeout = 12.0;
          };
          # Merged by name over SearXNG's own engine list.
          engines =
            lib.mapAttrsToList (name: weight: {
              inherit name weight;
              disabled = false;
              inactive = false;
            }) enginesOn
            ++ [
              # Google's results through its custom-search widget. On by
              # default; it counts double like the other big indexes.
              {
                name = "google cse";
                weight = 2;
              }
            ]
            ++ map (name: {
              inherit name;
              disabled = true;
            }) enginesOff;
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
    })
  ];
}
