# Homepage: one start page with every service Riley runs on the tailnet.
# Riley asked for it back on Dec 6 2026 (it was removed on Oct 31). His plan,
# from the "Homepage plan" tab of the Homelab Map sheet:
# - Stock homepage-dashboard module, official documented widgets only, no
#   custom CSS or JS.
# - Top bar: resources (storage drives, CPU temperature), clock and date.
# - Every service card: a site monitor dot (hover it for the response time).
# - Groups in order: Media, Infra, AI, GitHub; then the device pings.
# - Cards compact except Jellyfin and qBittorrent (live stats). qBittorrent's
#   card went on Dec 7 2026 (Riley's pick); its stats need no key, because
#   qBittorrent skips the login for requests from 127.0.0.1.
# - Bookmarks: WTAMU portal, GitHub, Pi-hole admin. No Pi-hole stats card.
# - Ping status for Minty and the Pi. No phone, no Surface.
# - Look: dark, zinc grey, white icons. Nothing loaded from outside services:
#   the icons are Material Design Icons copied into the package (white fill)
#   so the browser never fetches from a CDN.
# - Where: its own Tailscale Serve address, https://nixos.taile9f484.ts.net:3010,
#   and Chrome's start page on this desktop.
#
# His rule (Dec 6 2026): every service on any of his devices that is on
# Tailscale goes on this page, and the page is kept current whenever a
# service changes. Services without Tailscale stay off it. See nix-agent.md.
#
# Widget keys (Immich photo counts, Jellyfin stats) are not in git: Riley runs
# `pkexec homepage-keys` once and pastes each key (docs/guides/homepage.md).
# Until then those two cards show a key error; every status dot still works.
#
# https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/services/misc/homepage-dashboard.nix
# https://gethomepage.dev/configs/services/
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.homepage;
  inherit (config.my) tailnetHost;
  port = 3010;
  url = "https://${tailnetHost}:${toString port}";

  # Tailnet addresses. Plain-HTTP *.ts.net names fail in Chrome (it forces
  # HTTPS there), so plain-HTTP pages are linked by tailnet IP.
  desktopIp = "100.84.132.3";
  mintyIp = "100.117.150.108";
  mintyHost = "rileys-minty.taile9f484.ts.net";
  piIp = "100.96.188.54";
  serve = p: "https://${tailnetHost}:${toString p}";
  plain = ip: p: "http://${ip}:${toString p}";
  local = p: path: "http://127.0.0.1:${toString p}${path}";

  keysFile = "/var/lib/homepage-keys/keys.env";

  # Material Design Icons 7.4.47 (Apache-2.0), copied into the package with a
  # white fill. Only the icons listed here are copied.
  mdi = pkgs.fetchurl {
    url = "https://registry.npmjs.org/@mdi/svg/-/svg-7.4.47.tgz";
    hash = "sha256-3pLl3JzkbDkqtcU6pxkLGfgrQMtIhyoIP3iMfhPpH+8=";
  };
  icons = [
    "play-box-multiple"
    "movie-open"
    "television-classic"
    "filmstrip"
    "music-note"
    "subtitles-outline"
    "text-box-search-outline"
    "broom"
    "image-multiple"
    "chart-line"
    "heart-pulse"
    "docker"
    "bell-ring"
    "shield-key"
    "rss"
    "sitemap"
    "robot-outline"
    "cellphone-link"
    "remote-desktop"
    "gauge"
    "text-box-outline"
    "brain"
    "chat-processing"
    "github"
    "source-pull"
    "source-branch"
    "laptop"
    "raspberry-pi"
    "download"
    "fire"
    "text-search"
    "gamepad-variant"
    "magnify"
    "spider-web"
    "cellphone-text"
    "connection"
    "weather-night"
    "format-list-checks"
  ];
  icon = name: "/icons/white/${name}.svg";
  package = pkgs.homepage-dashboard.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      mkdir -p mdi $out/share/homepage/public/icons/white
      tar -xzf ${mdi} -C mdi
      for name in ${lib.escapeShellArgs icons}; do
        sed 's|<path |<path fill="#ffffff" |g' "mdi/package/svg/$name.svg" \
          > "$out/share/homepage/public/icons/white/$name.svg"
      done
      cp mdi/package/LICENSE $out/share/homepage/public/icons/white/LICENSE
    '';
  });

  card = name: attrs: {
    ${name} = {
      statusStyle = "dot";
    }
    // attrs;
  };
in
{
  options.my.services.homepage.enable =
    lib.mkEnableOption "Homepage, the start page for every tailnet service";

  config = lib.mkIf cfg.enable {
    services.homepage-dashboard = {
      enable = true;
      inherit package;
      listenPort = port;
      # The Host header arrives as the MagicDNS name through Serve, and as
      # 127.0.0.1:PORT on this PC (lessons.md, Jul 18 2026).
      allowedHosts = lib.concatStringsSep "," [
        "${tailnetHost}:${toString port}"
        tailnetHost
        "127.0.0.1:${toString port}"
        "localhost:${toString port}"
      ];

      settings = {
        title = "Homelab";
        theme = "dark";
        color = "zinc";
        headerStyle = "clean";
        statusStyle = "dot";
        hideVersion = true;
        layout = {
          Media = {
            style = "row";
            columns = 4;
          };
          Infra = {
            style = "row";
            columns = 4;
          };
          AI = {
            style = "row";
            columns = 4;
          };
          GitHub = {
            style = "row";
            columns = 4;
          };
          Devices = {
            style = "row";
            columns = 4;
          };
        };
      };

      widgets = [
        {
          resources = {
            label = "Storage";
            disk = [
              "/"
              "/vault"
              "/data"
              "/mnt/game-drive"
            ];
          };
        }
        {
          resources = {
            label = "CPU";
            cputemp = true;
            units = "imperial";
          };
        }
        {
          datetime = {
            text_size = "xl";
            format = {
              dateStyle = "medium";
              timeStyle = "short";
              hour12 = true;
            };
          };
        }
      ];

      services = [
        {
          Media = [
            (card "Jellyfin" {
              icon = icon "play-box-multiple";
              href = plain desktopIp 8096;
              description = "Movies, shows and music";
              siteMonitor = local 8096 "/health";
              widget = {
                type = "jellyfin";
                url = local 8096 "";
                key = "{{HOMEPAGE_VAR_JELLYFIN_KEY}}";
                enableBlocks = true;
                enableNowPlaying = true;
              };
            })
            (card "Immich" {
              icon = icon "image-multiple";
              href = serve 2283;
              description = "Photos";
              siteMonitor = local 2283 "/api/server/ping";
              widget = {
                type = "immich";
                url = local 2283 "";
                key = "{{HOMEPAGE_VAR_IMMICH_KEY}}";
                version = 2;
              };
            })
            (card "Seerr" {
              icon = icon "movie-open";
              href = plain desktopIp 5055;
              description = "Requests";
              siteMonitor = local 5055 "";
            })
            (card "Sonarr" {
              icon = icon "television-classic";
              href = plain desktopIp 8989;
              description = "TV shows";
              siteMonitor = local 8989 "/ping";
            })
            (card "Radarr" {
              icon = icon "filmstrip";
              href = plain desktopIp 7878;
              description = "Movies";
              siteMonitor = local 7878 "/ping";
            })
            (card "Lidarr" {
              icon = icon "music-note";
              href = plain desktopIp 8686;
              description = "Music";
              siteMonitor = local 8686 "/ping";
            })
            (card "Bazarr" {
              icon = icon "subtitles-outline";
              href = plain desktopIp 6767;
              description = "Subtitles";
              siteMonitor = local 6767 "";
            })
            (card "Prowlarr" {
              icon = icon "text-box-search-outline";
              href = plain desktopIp 9696;
              description = "Indexers";
              siteMonitor = local 9696 "/ping";
            })
            (card "qBittorrent" {
              icon = icon "download";
              href = plain desktopIp 8080;
              description = "Torrents, through PIA";
              siteMonitor = local 8080 "/api/v2/app/version";
              # No username or password: qBittorrent skips the login for
              # 127.0.0.1 (LocalHostAuth = false in arr/qbittorrent.nix).
              widget = {
                type = "qbittorrent";
                url = local 8080 "";
              };
            })
            (card "Cleanuparr" {
              icon = icon "broom";
              href = serve 11011;
              description = "Download cleanup";
              siteMonitor = local 11011 "";
            })
          ];
        }
        {
          Infra = [
            (card "Grafana" {
              icon = icon "chart-line";
              href = serve 3000;
              description = "Machine stats and logs";
              siteMonitor = local 3000 "/api/health";
            })
            (card "Prometheus" {
              icon = icon "fire";
              href = serve 9090;
              description = "Stats store behind Grafana";
              siteMonitor = local 9090 "/-/ready";
            })
            (card "Loki" {
              icon = icon "text-search";
              href = "${serve 3100}/services";
              description = "Log store behind Grafana (status list only)";
              siteMonitor = local 3100 "/ready";
            })
            (card "What's running" {
              icon = icon "format-list-checks";
              href = serve 8098;
              description = "Services, programs and who started them";
              siteMonitor = local 8098 "/state.json";
            })
            (card "What's running on Minty" {
              icon = icon "format-list-checks";
              href = "https://${mintyHost}:8098";
              description = "The same page for the laptop";
              siteMonitor = "https://${mintyHost}:8098/state.json";
            })
            (card "Uptime Kuma" {
              icon = icon "heart-pulse";
              href = serve 3001;
              description = "Uptime checks";
              siteMonitor = local 3001 "";
            })
            (card "Portainer" {
              icon = icon "docker";
              href = serve 9443;
              description = "Containers";
              siteMonitor = local 9000 "";
            })
            (card "ntfy" {
              icon = icon "bell-ring";
              href = serve 2586;
              description = "Phone notifications";
              siteMonitor = local 2586 "/v1/health";
            })
            (card "Vaultwarden" {
              icon = icon "shield-key";
              href = serve 8222;
              description = "Passwords";
              siteMonitor = local 8222 "/alive";
            })
            (card "FreshRSS" {
              icon = icon "rss";
              href = serve 8095;
              description = "Feeds";
              siteMonitor = local 8095 "";
            })
            (card "n8n" {
              icon = icon "sitemap";
              href = serve 5678;
              description = "Workflows";
              siteMonitor = local 5678 "/healthz";
            })
            (card "Nod" {
              icon = icon "robot-outline";
              href = serve 4310;
              description = "n8n Labs agent";
              siteMonitor = local 4310 "";
            })
            (card "Cassini hub" {
              icon = icon "cellphone-link";
              href = serve 8443;
              description = "Cassini app backend";
              siteMonitor = local 8093 "/v1/health";
            })
            (card "RustDesk" {
              icon = icon "remote-desktop";
              description = "Desktop remote control, ${desktopIp} port 21118 in the RustDesk app";
            })
            # Not a web page: friends join from Rust's F1 console.
            (card "Rust server" {
              icon = icon "gamepad-variant";
              description = "Rust 10000x: F1, client.connect ${desktopIp}:28015";
            })
            (card "Desktop metrics" {
              icon = icon "gauge";
              href = "${serve 9100}/metrics";
              description = "Node exporter on the desktop";
              siteMonitor = local 9100 "/metrics";
            })
            (card "Desktop journal" {
              icon = icon "text-box-outline";
              href = "${serve 19531}/browse";
              description = "Journal gateway on the desktop";
              siteMonitor = local 19531 "/browse";
            })
            (card "Minty metrics" {
              icon = icon "gauge";
              href = "${plain mintyIp 9100}/metrics";
              description = "Node exporter on Minty";
              siteMonitor = "${plain mintyIp 9100}/metrics";
            })
            (card "Minty journal" {
              icon = icon "text-box-outline";
              href = "${plain mintyIp 19531}/browse";
              description = "Journal gateway on Minty";
              siteMonitor = "${plain mintyIp 19531}/browse";
            })
          ];
        }
        {
          AI = [
            (card "PolyStrata" {
              icon = icon "brain";
              href = "https://${mintyHost}:8090";
              description = "Qwen4, Qwen3.6 and Flint on Minty";
              siteMonitor = "https://${mintyHost}:8090/health";
            })
            (card "Qwen Code (phone)" {
              icon = icon "cellphone-text";
              href = "https://${mintyHost}:4170";
              description = "Qwen Code chat on Minty; open your phone link (it holds the token)";
              siteMonitor = "https://${mintyHost}:4170/";
            })
            (card "Qwen connector" {
              icon = icon "connection";
              href = "https://${mintyHost}/.well-known/oauth-protected-resource/mcp";
              description = "Qwen on Minty for Claude (public, GitHub sign-in)";
              siteMonitor = "https://${mintyHost}/.well-known/oauth-protected-resource/mcp";
            })
            (card "Open WebUI" {
              icon = icon "chat-processing";
              href = plain mintyIp 3000;
              description = "Chat page on Minty";
              siteMonitor = "${plain mintyIp 3000}/health";
            })
            (card "SearXNG" {
              icon = icon "magnify";
              href = serve 8888;
              description = "Private search for agents and you";
              siteMonitor = local 8888 "/healthz";
            })
            (card "Harrier embeddings" {
              icon = icon "magnify";
              href = serve 8086;
              description = "Meaning search embeddings for Cassini";
              siteMonitor = local 8086 "/health";
            })
            (card "Qwen3 reranker" {
              icon = icon "text-search";
              href = serve 8110;
              description = "Re-ranks Cassini search hits";
              siteMonitor = local 8110 "/health";
            })
            (card "Crawl4AI" {
              icon = icon "spider-web";
              href = "${serve 11235}/playground";
              description = "Web pages to Markdown for agents (token needed)";
              siteMonitor = local 11235 "/health";
            })
            (card "OpenHands" {
              icon = icon "robot-outline";
              href = serve 8100;
              description = "Coding agent for the day (key needed)";
              siteMonitor = local 8100 "/canvas/";
            })
            (card "OpenHands Night" {
              icon = icon "weather-night";
              href = serve 8101;
              description = "Coding agent for the night (key needed)";
              siteMonitor = local 8101 "/canvas/";
            })
          ]
          ++ lib.optionals config.my.services.minicpm-ocr.enable [
            (card "MiniCPM-OCR" {
              icon = icon "text-box-search-outline";
              href = serve config.my.services.minicpm-ocr.parsePort;
              description = "Document OCR for Cassini";
              siteMonitor = local config.my.services.minicpm-ocr.parsePort "/health";
            })
          ];
        }
        {
          GitHub = [
            (card "Nix-forge" {
              icon = icon "github";
              href = "https://github.com/riley1802/Nix-forge";
              description = "This desktop's config";
            })
            (card "Pull requests" {
              icon = icon "source-pull";
              href = "https://github.com/pulls";
              description = "Your open PRs";
            })
            (card "Deploys" {
              icon = icon "source-branch";
              href = "https://github.com/riley1802/Nix-forge/actions";
              description = "Nix-forge checks and deploys";
            })
          ];
        }
        {
          Devices = [
            (card "Minty" {
              icon = icon "laptop";
              description = "Laptop, ${mintyIp}";
              ping = mintyIp;
            })
            (card "Raspberry Pi" {
              icon = icon "raspberry-pi";
              description = "Pi-hole, ${piIp}";
              ping = piIp;
            })
          ];
        }
      ];

      bookmarks = [
        {
          Bookmarks = [
            {
              "My Buff Portal" = [
                {
                  abbr = "WT";
                  href = "https://mybuff.wtamu.edu/";
                }
              ];
            }
            {
              GitHub = [
                {
                  abbr = "GH";
                  href = "https://github.com/riley1802";
                }
              ];
            }
            {
              "Pi-hole admin" = [
                {
                  abbr = "PH";
                  href = "http://${piIp}/admin";
                }
              ];
            }
          ];
        }
      ];
    };

    # Listen on loopback only; Tailscale Serve is the way in from the tailnet
    # (modules/network/tailscale.nix). Next.js reads HOSTNAME for the address.
    systemd.services.homepage-dashboard = {
      environment.HOSTNAME = "127.0.0.1";
      # The keys file, set here and not through the module's option (its name
      # and type changed between nixpkgs versions). Leading "-": Homepage
      # still starts before the keys exist.
      serviceConfig.EnvironmentFile = lib.mkForce "-${keysFile}";
    };
    networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ port ];

    # Widget keys live outside git, root-only, read by systemd at start.
    systemd.tmpfiles.rules = [ "d /var/lib/homepage-keys 0700 root root -" ];

    environment.systemPackages = [
      (pkgs.writeShellApplication {
        name = "homepage-keys";
        runtimeInputs = with pkgs; [
          coreutils
          curl
          systemd
        ];
        text = ''
          # Saves the Immich and Jellyfin API keys for Homepage's widgets,
          # checks each against its app, and restarts Homepage.
          # Run: pkexec homepage-keys   (Enter on an empty line keeps a key.)
          if [ "$(id -u)" != 0 ]; then
            echo "Run it as: pkexec homepage-keys" >&2
            exit 1
          fi
          file=${keysFile}
          immich=""
          jellyfin=""
          if [ -f "$file" ]; then
            immich=$(sed -n 's/^HOMEPAGE_VAR_IMMICH_KEY=//p' "$file")
            jellyfin=$(sed -n 's/^HOMEPAGE_VAR_JELLYFIN_KEY=//p' "$file")
          fi

          read -rsp "Paste the Immich API key, then Enter: " input; echo
          [ -n "$input" ] && immich=$input
          read -rsp "Paste the Jellyfin API key, then Enter: " input; echo
          [ -n "$input" ] && jellyfin=$input

          check() {
            if curl -fsS -o /dev/null --max-time 10 -H @- "$2"; then
              echo "$1 key: OK"
            else
              echo "$1 key: REJECTED (check it and run this again)"
            fi
          }
          [ -n "$immich" ] && printf 'x-api-key: %s\n' "$immich" \
            | check Immich ${local 2283 "/api/server/statistics"}
          [ -n "$jellyfin" ] && printf 'Authorization: MediaBrowser Token="%s"\n' "$jellyfin" \
            | check Jellyfin ${local 8096 "/System/Info"}

          umask 077
          mkdir -p "$(dirname "$file")"
          tmp=$(mktemp "$file.XXXXXX")
          printf 'HOMEPAGE_VAR_IMMICH_KEY=%s\nHOMEPAGE_VAR_JELLYFIN_KEY=%s\n' "$immich" "$jellyfin" > "$tmp"
          mv "$tmp" "$file"
          systemctl restart homepage-dashboard.service
          echo "Saved. Homepage restarted: ${url}"
        '';
      })
    ];

    # Chrome's start page on this desktop, as a recommended policy: it's the
    # default, and Settings can still change it.
    # https://chromeenterprise.google/policies/#RestoreOnStartupURLs
    environment.etc."opt/chrome/policies/recommended/homepage.json" =
      lib.mkIf config.my.desktop.chrome.enable
        {
          text = builtins.toJSON {
            RestoreOnStartup = 4;
            RestoreOnStartupURLs = [ url ];
            HomepageLocation = url;
            HomepageIsNewTabPage = false;
            ShowHomeButton = true;
          };
        };
  };
}
