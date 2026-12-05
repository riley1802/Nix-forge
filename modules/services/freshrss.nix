# FreshRSS: one reader for news, blogs, YouTube channels and subreddits,
# on the phone (Google Reader API apps) and in the browser.
# Riley's picks, Dec 4-5, one topic at a time:
# - Reach: tailnet only. Tailscale Serve gives HTTPS on 8095; nginx listens
#   on 127.0.0.1:8095 only (modules/network/tailscale.nix).
# - Sign-in: none. The tailnet is the lock; anyone on it lands in the
#   "admin" user. The API stays on (the sheet has n8n pulling items from
#   FreshRSS), and API apps need the API password Riley sets once on the
#   Profile page.
# - Database: the desktop's shared Postgres (Immich and the Cassini hub use
#   it too). Adding the "freshrss" database and role restarts
#   postgresql-setup, which stops and starts Postgres, Immich and the hub
#   for a few seconds on the deploy that adds them (see jarvis-hub.nix).
#   Peer auth over /run/postgresql as the freshrss system user, no password.
#   The nightly pg_dumpall in infra/backup.nix covers it.
# - Starting feeds: the 20 Riley picked (Dec 5), imported once by
#   freshrss-feeds. Changing the list below imports it again; FreshRSS skips
#   feeds that already exist, and ones he deleted stay deleted until then.
# https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/services/web-apps/freshrss.nix
# https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/tests/freshrss/pgsql.nix
# https://freshrss.github.io/FreshRSS/en/admins/09_AccessControl.html
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.freshrss;
  frss = config.services.freshrss;

  # Checked from the desktop Dec 4 2026: each answered 200 with recent posts.
  feeds = {
    NixOS = [
      {
        title = "NixOS announcements";
        url = "https://nixos.org/blog/announcements-rss.xml";
      }
      {
        title = "NixOS Discourse: Announcements";
        url = "https://discourse.nixos.org/c/announcements/8.rss";
      }
    ];
    "Self-hosting" = [
      {
        title = "selfh.st";
        url = "https://selfh.st/rss/";
      }
      {
        title = "ServeTheHome";
        url = "https://www.servethehome.com/feed/";
      }
      {
        title = "Jeff Geerling";
        url = "https://www.jeffgeerling.com/blog.xml";
      }
    ];
    "Local AI" = [
      {
        title = "Hugging Face blog";
        url = "https://huggingface.co/blog/feed.xml";
      }
      {
        title = "Ollama blog";
        url = "https://ollama.com/blog/rss.xml";
      }
      {
        title = "Simon Willison";
        url = "https://simonwillison.net/atom/everything/";
      }
    ];
    Rust = [
      {
        title = "This Week in Rust";
        url = "https://this-week-in-rust.org/rss.xml";
      }
      {
        title = "Rust Blog";
        url = "https://blog.rust-lang.org/feed.xml";
      }
    ];
    Astronomy = [
      {
        title = "NASA";
        url = "https://www.nasa.gov/feed/";
      }
      {
        title = "Space.com";
        url = "https://www.space.com/feeds/all";
      }
      {
        title = "EarthSky";
        url = "https://earthsky.org/feed/";
      }
    ];
    Gaming = [
      {
        # Steam app 655500 is MX Bikes (store.steampowered.com/app/655500/MX_Bikes/).
        title = "MX Bikes news (Steam)";
        url = "https://store.steampowered.com/feeds/news/app/655500/";
      }
    ];
    "Tech news" = [
      {
        title = "Ars Technica";
        url = "https://feeds.arstechnica.com/arstechnica/index";
      }
      {
        title = "Phoronix";
        url = "https://www.phoronix.com/rss.php";
      }
      {
        title = "LWN";
        url = "https://lwn.net/headlines/newrss";
      }
      {
        title = "Hacker News 200+";
        url = "https://hnrss.org/frontpage?points=200";
      }
      {
        title = "The Verge";
        url = "https://www.theverge.com/rss/index.xml";
      }
      {
        title = "Tom's Hardware";
        url = "https://www.tomshardware.com/feeds/all";
      }
    ];
  };

  x = lib.escapeXML;
  opml = pkgs.writeText "freshrss-starter-feeds.opml" ''
    <?xml version="1.0" encoding="UTF-8"?>
    <opml version="2.0">
      <head><title>Starter feeds</title></head>
      <body>
    ${lib.concatStrings (
      lib.mapAttrsToList (category: list: ''
        <outline text="${x category}">
        ${lib.concatMapStrings (feed: ''
          <outline type="rss" text="${x feed.title}" xmlUrl="${x feed.url}"/>
        '') list}
        </outline>
      '') feeds
    )}
      </body>
    </opml>
  '';
  # A new list means a new stamp, so the import runs again.
  stamp = "${frss.dataDir}/.starter-feeds-${
    builtins.substring 0 12 (builtins.hashString "sha256" (builtins.toJSON feeds))
  }";

  pgUnits = [ "postgresql-setup.service" ];
in
{
  options.my.services.freshrss = {
    enable = lib.mkEnableOption "FreshRSS";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8095;
      description = "Port on 127.0.0.1, and the HTTPS port on the tailnet (modules/network/tailscale.nix).";
    };
  };

  config = lib.mkIf cfg.enable {
    services = {
      freshrss = {
        enable = true;
        baseUrl = "https://${config.my.tailnetHost}:${toString cfg.port}";
        authType = "none";
        api.enable = true;
        database = {
          type = "pgsql";
          # A socket folder and no port: FreshRSS then connects over the socket.
          host = "/run/postgresql";
          port = null;
          user = "freshrss";
          name = "freshrss";
        };
      };

      nginx.virtualHosts.${frss.virtualHost}.listen = [
        {
          addr = "127.0.0.1";
          inherit (cfg) port;
        }
      ];

      # Same server as Immich and the Cassini hub; only a database and a role
      # are added.
      postgresql = {
        enable = true;
        ensureDatabases = [ "freshrss" ];
        ensureUsers = [
          {
            name = "freshrss";
            ensureDBOwnership = true;
          }
        ];
      };
    };

    systemd.services = {
      # The upstream unit doesn't wait for Postgres.
      freshrss-config = {
        after = pgUnits;
        requires = pgUnits;
      };
      freshrss-updater = {
        after = pgUnits;
        requires = pgUnits;
      };

      freshrss-feeds = {
        description = "Import FreshRSS's starting feeds once";
        after = [ "freshrss-config.service" ];
        requires = [ "freshrss-config.service" ];
        wantedBy = [ "multi-user.target" ];
        inherit (config.systemd.services.freshrss-config) environment;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          User = frss.user;
          Group = config.users.users.${frss.user}.group;
          WorkingDirectory = frss.package;
          ReadWritePaths = frss.dataDir;
          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
          NoNewPrivileges = true;
        };
        script = ''
          if [ ! -e ${stamp} ]; then
            ./cli/import-for-user.php --user ${frss.defaultUser} --filename ${opml}
            touch ${stamp}
          fi
        '';
      };
    };
  };
}
