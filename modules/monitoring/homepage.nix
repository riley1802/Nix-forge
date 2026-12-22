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
# service changes. Services without Tailscale stay off it. See
# docs/agents/nix-agent.md.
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
  cfg = config.my.monitoring.homepage;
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
  # white fill. Only the icons the cards use are copied.
  mdi = pkgs.fetchurl {
    url = "https://registry.npmjs.org/@mdi/svg/-/svg-7.4.47.tgz";
    hash = "sha256-3pLl3JzkbDkqtcU6pxkLGfgrQMtIhyoIP3iMfhPpH+8=";
  };
  icons = lib.sort lib.lessThan (
    lib.unique (
      lib.concatMap (
        c:
        lib.concatMap (
          v:
          let
            m = builtins.match "/icons/white/(.*)[.]svg" (v.icon or "");
          in
          lib.optional (m != null) (lib.head m)
        ) (lib.attrValues c)
      ) (lib.concatLists (lib.attrValues cfg.cards))
    )
  );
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
  options.my.monitoring.homepage = {
    enable = lib.mkEnableOption "Homepage, the start page for every tailnet service";
    cards = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf (lib.types.attrsOf lib.types.anything));
      default = { };
      description = ''
        Service cards by group (Media, Infra, AI, GitHub, Devices). Each module
        adds its own card with lib.mkOrder N, so the page keeps its order:
        my.monitoring.homepage.cards.Media = lib.mkOrder 530 [ (hp.card "Seerr" { ... }) ];
      '';
    };
    link = lib.mkOption {
      type = lib.types.attrsOf lib.types.raw;
      readOnly = true;
      default = {
        inherit
          card
          icon
          serve
          plain
          local
          desktopIp
          ;
      };
      description = "Helpers for a module's card: card, icon, serve (tailnet HTTPS), plain, local (status check on this PC), desktopIp.";
    };
  };

  config = lib.mkMerge [
    {
      # Homepage: tailnet only, no sign-in. Declared even when off, so
      # network/tailscale turns the route off (tailscaled keeps a route until
      # it is turned off).
      my.network.tailscale.routes = lib.mkOrder 580 [
        {
          inherit port;
          on = cfg.enable;
        }
      ];
    }
    (lib.mkIf cfg.enable {
      # Cards for things that aren't desktop modules: Minty, GitHub, the devices.
      my.monitoring.homepage.cards = {
        Infra = lib.mkMerge [
          (lib.mkOrder 520 [
            (card "What's running on Minty" {
              icon = icon "format-list-checks";
              href = "https://${mintyHost}:8098";
              description = "The same page for the laptop";
              siteMonitor = "https://${mintyHost}:8098/state.json";
            })
          ])
          (lib.mkOrder 610 [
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
          ])
        ];
        AI = lib.mkOrder 510 [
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
        ];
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
      };

      # Phone alert when this stops answering (monitoring/whats-running).
      my.monitoring.whats-running.checks.Homepage = {
        url = "http://127.0.0.1:3010/";
        unit = "homepage-dashboard.service";
      };

      services.homepage-dashboard = {
        enable = true;
        inherit package;
        listenPort = port;
        # The Host header arrives as the MagicDNS name through Serve, and as
        # 127.0.0.1:PORT on this PC (docs/agents/lessons.md, Jul 18 2026).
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

        # Groups in Riley's order; the cards come from each module (cards option).
        services = map (group: { ${group} = cfg.cards.${group} or [ ]; }) [
          "Media"
          "Infra"
          "AI"
          "GitHub"
          "Devices"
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
    })
  ];
}
