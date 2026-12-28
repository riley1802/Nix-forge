# AdGuard Home: DNS and ad blocking for the home network and the tailnet, so
# the Pi doesn't have to do it (Riley's pick over Pi-hole, Dec 27 2026).
#
# Who asks what:
#   phone, laptop, TV at home -> LAN address:53       \
#   phone and laptop away     -> tailnet address:53    > AdGuard Home -> Cloudflare over TLS
#   this desktop -> dnsproxy (127.0.0.1) -> 127.0.0.3:53 /
# dnsproxy stays the desktop's own resolver (network/dnsproxy.nix) and goes
# straight to Cloudflare when AdGuard Home doesn't answer, so a broken ad
# blocker can't take this desktop's DNS with it.
#
# Not public, three times over: it listens on those three IPv4 addresses only,
# the firewall opens 53 on the home cable and tailscale0 only, and
# allowed_clients drops any other address.
#
# Nix owns the settings below: whatever is changed for them in the web page
# is put back at the next start. The page keeps the rest (allow and block
# rules, per-device settings, how long the log is kept).
#
# Sign-in: `pkexec adguard-password`. Until it has run, the page has a random
# password nobody knows; without any user AdGuard Home would have no sign-in.
#
# Guide: docs/guides/adguard-home.md
# https://github.com/NixOS/nixpkgs/blob/nixos-26.11/nixos/modules/services/networking/adguardhome.nix
# https://github.com/AdguardTeam/AdGuardHome/wiki/Configuration
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.network.adguardhome;
  hp = config.my.monitoring.homepage.link;
  tailnetZone = lib.concatStringsSep "." (lib.drop 1 (lib.splitString "." config.my.tailnetHost));
  magicDns = "100.100.100.100:53";
  loginDir = "/var/lib/adguardhome-login";
  loginFile = "${loginDir}/users.yaml";

  # Device names for tailnet addresses (100.64.0.0/10), one zone per /16.
  tailnetReverse = lib.concatMapStringsSep "/" (n: "${toString n}.100.in-addr.arpa") (
    lib.range 64 127
  );

  # Reads a password on stdin and writes AdGuard Home's users file. The
  # password never reaches a command line, the Nix store or git.
  # AdGuard Home wants bcrypt:
  # https://github.com/AdguardTeam/AdGuardHome/wiki/Configuration#password-reset
  writeLogin = pkgs.writeShellScript "adguardhome-write-login" ''
    set -euo pipefail
    umask 077
    hash=$(${pkgs.mkpasswd}/bin/mkpasswd --method=bcrypt --rounds=10 --stdin)
    ${pkgs.coreutils}/bin/mkdir -p ${loginDir}
    tmp=$(${pkgs.coreutils}/bin/mktemp ${loginDir}/users.XXXXXX)
    printf 'users:\n  - name: "%s"\n    password: "%s"\n' ${lib.escapeShellArg cfg.webUser} "$hash" > "$tmp"
    ${pkgs.coreutils}/bin/mv "$tmp" ${loginFile}
  '';
in
{
  options.my.network.adguardhome = {
    enable = lib.mkEnableOption "AdGuard Home, DNS and ad blocking for the home network and the tailnet";
    lanAddress = lib.mkOption {
      type = lib.types.str;
      description = "This computer's home-network address. The router must keep it fixed, because it hands it out as the DNS server.";
    };
    tailnetAddress = lib.mkOption {
      type = lib.types.str;
      description = "This computer's Tailscale address.";
    };
    lanSubnet = lib.mkOption {
      type = lib.types.str;
      description = "The home network. Lookups from outside it and the tailnet are dropped.";
    };
    router = lib.mkOption {
      type = lib.types.str;
      description = "The router's address: router.home, and the names of home devices.";
    };
    localAddress = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.3";
      readOnly = true;
      description = "Where dnsproxy reaches AdGuard Home (127.0.0.1 is dnsproxy itself, 127.0.0.2 the VPN's copy).";
    };
    webPort = lib.mkOption {
      type = lib.types.port;
      default = 3053;
      description = "Web page port on 127.0.0.1, and the HTTPS port on the tailnet.";
    };
    webUser = lib.mkOption {
      type = lib.types.str;
      default = "riley";
      description = "User name for the web page.";
    };
  };

  config = lib.mkMerge [
    {
      # AdGuard Home: tailnet only, sign-in. Declared even when off, so
      # network/tailscale turns the route off (tailscaled keeps a route until
      # it is turned off).
      my.network.tailscale.routes = lib.mkOrder 640 [
        {
          port = cfg.webPort;
          on = cfg.enable;
        }
      ];
    }
    (lib.mkIf cfg.enable {
      # Homepage card (monitoring/homepage); the number keeps its place on the page.
      my.monitoring.homepage.cards.Infra = lib.mkOrder 525 [
        (hp.card "AdGuard Home" {
          icon = hp.icon "shield-check";
          href = hp.serve cfg.webPort;
          description = "DNS and ad blocking for every device";
          siteMonitor = hp.local cfg.webPort "/login.html";
        })
      ];

      # Phone alert when this stops answering (monitoring/whats-running).
      my.monitoring.whats-running.checks."AdGuard Home" = {
        url = "http://127.0.0.1:${toString cfg.webPort}/login.html";
        unit = "adguardhome.service";
      };

      services.adguardhome = {
        enable = true;
        mutableSettings = true;
        settings = {
          http.address = "127.0.0.1:${toString cfg.webPort}";
          dns = {
            bind_hosts = [
              cfg.localAddress
              cfg.lanAddress
              cfg.tailnetAddress
            ];
            port = 53;
            # Same encrypted upstreams as dnsproxy. They are addresses, so
            # nothing has to be looked up first; bootstrap_dns is only used if
            # an upstream is ever given by name.
            upstream_dns = [
              "[/${tailnetZone}/]${magicDns}"
              "tls://1.1.1.1"
              "tls://1.0.0.1"
            ];
            bootstrap_dns = [
              "1.1.1.1"
              "1.0.0.1"
            ];
            # The default allows 20 lookups a second for the whole home
            # network together. That is for public servers.
            ratelimit = 0;
            allowed_clients = [
              "127.0.0.0/8"
              cfg.lanSubnet
              "100.64.0.0/10"
            ];
            # This computer's /etc/hosts says nixos = 127.0.0.2, which is
            # wrong for every other device.
            hostsfile_enabled = false;
            # Names for the devices in the log: the router knows the home
            # ones, MagicDNS the tailnet ones. Left empty, AdGuard Home would
            # ask this computer's resolver, which asks AdGuard Home.
            use_private_ptr_resolvers = true;
            private_networks = [
              cfg.lanSubnet
              "100.64.0.0/10"
            ];
            local_ptr_upstreams = [
              cfg.router
              "[/${tailnetReverse}/]${magicDns}"
            ];
          };
          # Don't look up who owns each device's address on the internet.
          clients.runtime_sources = {
            whois = false;
            hosts = false;
          };
          filtering = {
            filtering_enabled = true;
            filters_update_interval = 24;
            rewrites_enabled = true;
            # Pi-hole's local record.
            rewrites = [
              {
                domain = "router.home";
                answer = cfg.router;
                enabled = true;
              }
            ];
          };
          # The Pi-hole's two lists.
          filters = [
            {
              id = 1;
              name = "StevenBlack hosts";
              url = "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts";
              enabled = true;
            }
            {
              id = 2;
              name = "OISD Big";
              url = "https://big.oisd.nl/";
              enabled = true;
            }
          ];
        };
      };

      # Lets AdGuard Home listen on the home and tailnet addresses before they
      # exist. Without it, a late router or a signed-out Tailscale would stop
      # DNS for the whole house.
      boot.kernel.sysctl."net.ipv4.ip_nonlocal_bind" = 1;

      systemd.services = {
        # A random, unknown password until Riley sets one, so the page is
        # never open without a sign-in.
        adguardhome-login = {
          description = "AdGuard Home: lock the web page until a password is set";
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = ''
            if [ ! -s ${loginFile} ]; then
              ${pkgs.openssl}/bin/openssl rand -hex 32 | ${writeLogin}
            fi
          '';
        };

        adguardhome = {
          requires = [ "adguardhome-login.service" ];
          after = [
            "adguardhome-login.service"
            "systemd-sysctl.service"
          ];
          # On a deploy, restart in one go; the default stops it first and
          # starts it only after the whole switch.
          stopIfChanged = false;
          # After the module has merged the settings above into its file.
          preStart = lib.mkAfter ''
            ${lib.getExe pkgs.yaml-merge} "$STATE_DIRECTORY/AdGuardHome.yaml" "$CREDENTIALS_DIRECTORY/users" \
              > "$STATE_DIRECTORY/AdGuardHome.yaml.tmp"
            mv "$STATE_DIRECTORY/AdGuardHome.yaml.tmp" "$STATE_DIRECTORY/AdGuardHome.yaml"
          '';
          serviceConfig = {
            LoadCredential = "users:${loginFile}";
            RestartSec = lib.mkForce 2;
          };
        };
      };

      networking.firewall.interfaces = lib.genAttrs [ config.my.lanInterface "tailscale0" ] (_: {
        allowedTCPPorts = [ 53 ];
        allowedUDPPorts = [ 53 ];
      });

      environment.systemPackages = [
        (pkgs.writeShellApplication {
          name = "adguard-password";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.systemd
          ];
          text = ''
            # Sets the password for AdGuard Home's web page.
            # Run: pkexec adguard-password
            if [ "$(id -u)" != 0 ]; then
              echo "Run it as: pkexec adguard-password" >&2
              exit 1
            fi
            read -rsp "New password for AdGuard Home (8 to 72 characters): " first; echo
            read -rsp "The same password again: " second; echo
            if [ "$first" != "$second" ]; then
              echo "They don't match. Nothing changed." >&2
              exit 1
            fi
            length=$(printf %s "$first" | wc -c)
            if [ "$length" -lt 8 ] || [ "$length" -gt 72 ]; then
              echo "It has to be 8 to 72 characters. Nothing changed." >&2
              exit 1
            fi
            printf '%s\n' "$first" | ${writeLogin}
            systemctl restart adguardhome.service
            echo "Saved. Sign in as ${cfg.webUser} at ${hp.serve cfg.webPort}"
          '';
        })
      ];
    })
  ];
}
