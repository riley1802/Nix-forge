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
#   for a few seconds on the deploy that adds them (see cassini-hub.nix).
#   Peer auth over /run/postgresql as the freshrss system user, no password.
# - Starting feeds: Riley's Dec 5 list, plus the Dec 19 2026 Cards sources
#   (Homelab, Local news, U.S. news, National news, World news, and extra
#   Self-hosting and Gaming feeds). Imported by freshrss-feeds. Changing
#   the list below imports it again; FreshRSS skips feeds that already
#   exist, and ones he deleted stay deleted until then.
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
  cfg = config.my.apps.freshrss;
  hp = config.my.monitoring.homepage.link;
  frss = config.services.freshrss;

  # Original 20 checked from the desktop Dec 4 2026. Cards feeds checked
  # from Minty Dec 19 2026: each URL returned a valid feed with a post in
  # the last 7 days, except MX Bikes (already on the Dec 5 list). Dec 21 2026: 41
  # more feeds, about 4 per category (Riley's pick); each URL was fetched from Minty
  # and returned a valid feed with a post in the last 7 days.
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
      {
        title = "NixOS Discourse: top this week";
        url = "https://discourse.nixos.org/top.rss?period=weekly";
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
      {
        title = "Home Assistant";
        url = "https://www.home-assistant.io/atom.xml";
      }
      {
        title = "Docker blog";
        url = "https://www.docker.com/blog/feed/";
      }
      {
        title = "Noted";
        url = "https://noted.lol/rss/";
      }
      {
        title = "XDA Developers";
        url = "https://www.xda-developers.com/feed/";
      }
      {
        title = "How-To Geek";
        url = "https://www.howtogeek.com/feed/";
      }
      {
        title = "Immich releases";
        url = "https://github.com/immich-app/immich/releases.atom";
      }
      {
        title = "It's FOSS";
        url = "https://itsfoss.com/feed/";
      }
      {
        title = "Tailscale blog";
        url = "https://tailscale.com/blog/index.xml";
      }
    ];
    Homelab = [
      {
        title = "Lawrence Systems";
        url = "https://www.youtube.com/feeds/videos.xml?channel_id=UCHkYOD-3fZbuGhwsADBd9ZQ";
      }
      {
        title = "Craft Computing";
        url = "https://www.youtube.com/feeds/videos.xml?channel_id=UCp3yVOm6A55nx65STpm3tXQ";
      }
      {
        title = "Raid Owl";
        url = "https://www.youtube.com/feeds/videos.xml?channel_id=UC9evhW4JB_UdXSLeZGy8lGw";
      }
      {
        title = "Wolfgang's Channel";
        url = "https://www.youtube.com/feeds/videos.xml?channel_id=UCsnGwSIHyoYN0kiINAGUKxg";
      }
      {
        title = "Jim's Garage";
        url = "https://www.youtube.com/feeds/videos.xml?channel_id=UCUUTdohVElFLSP4NBnlPEwA";
      }
      {
        title = "Hardware Haven";
        url = "https://www.youtube.com/feeds/videos.xml?channel_id=UCgdTVe88YVSrOZ9qKumhULQ";
      }
      {
        title = "Techno Tim";
        url = "https://www.youtube.com/feeds/videos.xml?channel_id=UC5UAwBUum7CPN5buc-_N1Fw";
      }
      {
        title = "TrueNAS";
        url = "https://www.truenas.com/feed/";
      }
      {
        title = "Level1Techs";
        url = "https://www.youtube.com/feeds/videos.xml?channel_id=UC4w1YQAJMWOz4qtxinq55LQ";
      }
      {
        title = "NetworkChuck";
        url = "https://www.youtube.com/feeds/videos.xml?channel_id=UC9x0AN7BWHpCDHSm9NiJFJQ";
      }
      {
        title = "Christian Lempa";
        url = "https://www.youtube.com/feeds/videos.xml?channel_id=UCZNhwA1B5YqiY1nLzmM0ZRg";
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
      {
        title = "Ahead of AI";
        url = "https://magazine.sebastianraschka.com/feed";
      }
      {
        title = "Latent Space";
        url = "https://www.latent.space/feed";
      }
      {
        title = "Ollama releases";
        url = "https://github.com/ollama/ollama/releases.atom";
      }
      {
        title = "Unsloth releases";
        url = "https://github.com/unslothai/unsloth/releases.atom";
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
      {
        title = "RustSec advisories";
        url = "https://rustsec.org/feed.xml";
      }
      {
        title = "Rustacean Station";
        url = "https://rustacean-station.org/podcast.rss";
      }
      {
        title = "Rust Foundation blog";
        url = "https://rustfoundation.org/feed/";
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
      {
        title = "Universe Today";
        url = "https://www.universetoday.com/feed";
      }
      {
        title = "SpaceNews";
        url = "https://spacenews.com/feed/";
      }
      {
        title = "ESA Space Science";
        url = "https://www.esa.int/rssfeed/Our_Activities/Space_Science";
      }
      {
        title = "NASA JPL news";
        url = "https://www.jpl.nasa.gov/feeds/news";
      }
    ];
    Gaming = [
      {
        # Steam app 655500 is MX Bikes (store.steampowered.com/app/655500/MX_Bikes/).
        title = "MX Bikes news (Steam)";
        url = "https://store.steampowered.com/feeds/news/app/655500/";
      }
      {
        # Steam app 284160 is BeamNG.drive.
        title = "BeamNG.drive news (Steam)";
        url = "https://store.steampowered.com/feeds/news/app/284160/";
      }
      {
        title = "Rust (Facepunch)";
        url = "https://rust.facepunch.com/rss/blog/";
      }
      {
        title = "PC Gamer";
        url = "https://www.pcgamer.com/rss/";
      }
      {
        title = "Rock Paper Shotgun";
        url = "https://www.rockpapershotgun.com/feed";
      }
      {
        title = "Eurogamer";
        url = "https://www.eurogamer.net/feed";
      }
      {
        title = "IGN";
        url = "https://feeds.ign.com/ign/games-all";
      }
      {
        title = "GamingOnLinux";
        url = "https://www.gamingonlinux.com/article_rss.php";
      }
      {
        title = "Polygon";
        url = "https://www.polygon.com/rss/index.xml";
      }
      {
        title = "Kotaku";
        url = "https://kotaku.com/rss";
      }
      {
        title = "GameSpot";
        url = "https://www.gamespot.com/feeds/news/";
      }
    ];
    "Local news" = [
      {
        title = "KFDA NewsChannel 10";
        url = "https://www.newschannel10.com/arc/outboundfeeds/rss/?outputType=xml";
      }
      {
        title = "ABC 7 Amarillo";
        url = "https://abc7amarillo.com/news/local.rss";
      }
      {
        title = "MyHighPlains";
        url = "https://www.myhighplains.com/news/local-news/feed/";
      }
      {
        title = "Texas Tribune";
        url = "https://www.texastribune.org/feeds/main/";
      }
      {
        title = "Texas Standard";
        url = "https://www.texasstandard.org/feed/";
      }
      {
        title = "Texas Observer";
        url = "https://www.texasobserver.org/feed/";
      }
    ];
    "U.S. news" = [
      {
        title = "NPR News";
        url = "https://feeds.npr.org/1003/rss.xml";
      }
      {
        title = "BBC US & Canada";
        url = "https://feeds.bbci.co.uk/news/world/us_and_canada/rss.xml";
      }
      {
        title = "PBS NewsHour";
        url = "https://www.pbs.org/newshour/feeds/rss/headlines";
      }
      {
        title = "The Guardian US";
        url = "https://www.theguardian.com/us-news/rss";
      }
      {
        title = "CBS News US";
        url = "https://www.cbsnews.com/latest/rss/us";
      }
      {
        title = "ABC News US";
        url = "https://abcnews.go.com/abcnews/usheadlines";
      }
      {
        title = "NBC News US";
        url = "https://feeds.nbcnews.com/nbcnews/public/us-news";
      }
      {
        title = "NYT US";
        url = "https://rss.nytimes.com/services/xml/rss/nyt/US.xml";
      }
      {
        title = "Washington Post National";
        url = "https://feeds.washingtonpost.com/rss/national";
      }
      {
        title = "Christian Science Monitor USA";
        url = "https://rss.csmonitor.com/feeds/usa";
      }
      {
        title = "Stateline";
        url = "https://stateline.org/feed/";
      }
    ];
    "National news" = [
      {
        title = "The Hill";
        url = "https://thehill.com/feed/";
      }
      {
        title = "NPR Politics";
        url = "https://feeds.npr.org/1014/rss.xml";
      }
      {
        title = "PBS NewsHour Politics";
        url = "https://www.pbs.org/newshour/feeds/rss/politics";
      }
      {
        title = "Roll Call";
        url = "https://rollcall.com/feed/";
      }
      {
        title = "SCOTUSblog";
        url = "https://www.scotusblog.com/feed/";
      }
      {
        title = "Federal News Network";
        url = "https://federalnewsnetwork.com/feed/";
      }
      {
        title = "Politico Politics";
        url = "https://rss.politico.com/politics-news.xml";
      }
      {
        title = "NYT Politics";
        url = "https://rss.nytimes.com/services/xml/rss/nyt/Politics.xml";
      }
      {
        title = "CBS Politics";
        url = "https://www.cbsnews.com/latest/rss/politics";
      }
      {
        title = "Washington Post Politics";
        url = "https://feeds.washingtonpost.com/rss/politics";
      }
    ];
    "World news" = [
      {
        title = "BBC World";
        url = "https://feeds.bbci.co.uk/news/world/rss.xml";
      }
      {
        title = "NPR World";
        url = "https://feeds.npr.org/1004/rss.xml";
      }
      {
        title = "The Guardian World";
        url = "https://www.theguardian.com/world/rss";
      }
      {
        title = "Al Jazeera";
        url = "https://www.aljazeera.com/xml/rss/all.xml";
      }
      {
        title = "France 24";
        url = "https://www.france24.com/en/rss";
      }
      {
        title = "DW";
        url = "https://rss.dw.com/rdf/rss-en-world";
      }
      {
        title = "UN News";
        url = "https://news.un.org/feed/subscribe/en/news/all/rss.xml";
      }
      {
        title = "ABC News World";
        url = "https://abcnews.go.com/abcnews/internationalheadlines";
      }
      {
        title = "NYT World";
        url = "https://rss.nytimes.com/services/xml/rss/nyt/World.xml";
      }
      {
        title = "CBC World";
        url = "https://www.cbc.ca/webfeed/rss/rss-world";
      }
      {
        title = "Euronews";
        url = "https://www.euronews.com/rss";
      }
      {
        title = "Sky News World";
        url = "https://feeds.skynews.com/feeds/rss/world.xml";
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
      {
        title = "The Register";
        url = "https://www.theregister.com/headlines.atom";
      }
      {
        title = "BleepingComputer";
        url = "https://www.bleepingcomputer.com/feed/";
      }
      {
        title = "Krebs on Security";
        url = "https://krebsonsecurity.com/feed/";
      }
      {
        title = "9to5Linux";
        url = "https://9to5linux.com/feed";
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
  options.my.apps.freshrss = {
    enable = lib.mkEnableOption "FreshRSS";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8095;
      description = "Port on 127.0.0.1, and the HTTPS port on the tailnet (modules/network/tailscale.nix).";
    };
  };

  config = lib.mkMerge [
    {
      # FreshRSS: tailnet only, no sign-in. Declared even when off, so network/tailscale turns the
      # route off (tailscaled keeps a route until it is turned off).
      my.network.tailscale.routes = lib.mkOrder 560 [
        {
          port = 8095;
          on = cfg.enable;
        }
      ];
    }
    (lib.mkIf cfg.enable {
      # Homepage card (monitoring/homepage); the number keeps its place on the page.
      my.monitoring.homepage.cards.Infra = lib.mkOrder 550 [
        (hp.card "FreshRSS" {
          icon = hp.icon "rss";
          href = hp.serve 8095;
          description = "Feeds";
          siteMonitor = hp.local 8095 "";
        })
      ];

      # Phone alert when this stops answering (monitoring/whats-running).
      my.monitoring.whats-running.checks.FreshRSS = {
        url = "http://127.0.0.1:8095/";
        unit = "phpfpm-freshrss.service";
      };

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
    })
  ];
}
