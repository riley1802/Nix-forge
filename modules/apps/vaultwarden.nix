# Vaultwarden: a Bitwarden-compatible password server, so the Bitwarden apps
# on the phone, Minty and the browser sync with the desktop instead of Google.
# Riley's picks, Dec 4, one topic at a time:
# - Reach: tailnet only. Tailscale Serve gives HTTPS on 8222 (the Bitwarden
#   apps need HTTPS); the process listens on 127.0.0.1:8222. With Tailscale
#   off, the apps keep an encrypted copy and can unlock and read it, but not
#   save or change logins until they reach the server again.
# - Database: SQLite, Vaultwarden's default, one file in /var/lib/vaultwarden.
#   Nothing here depends on the shared Postgres.
# - First account: "open, then close". Sign-up was on only until Riley made
#   his account (Dec 4); it is off now. To let someone else in later, set
#   my.apps.vaultwarden.signups = true in hosts/nixos/default.nix.
# The admin page stays off (no ADMIN_TOKEN). No mail server, so no email
# verification or invites by mail. Push sync (Bitwarden's relay) is off;
# the apps pick up changes when they open or refresh.
#
# Backup: the module's backup-vaultwarden copies the database with SQLite's
# online backup and the other files (keys, attachments) to
# /var/backup/vaultwarden at 04:45. That copy is on this same computer;
# nothing sends it anywhere else (the off-site backup module, which never ran,
# was removed Dec 21 2026).
# https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/services/security/vaultwarden/default.nix
# https://github.com/dani-garcia/vaultwarden/wiki/Backing-up-your-vault
# https://github.com/dani-garcia/vaultwarden/blob/main/src/config.rs
{ config, lib, ... }:
let
  cfg = config.my.apps.vaultwarden;
  hp = config.my.monitoring.homepage.link;
in
{
  options.my.apps.vaultwarden = {
    enable = lib.mkEnableOption "Vaultwarden";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8222;
      description = "Port on 127.0.0.1, and the HTTPS port on the tailnet (modules/network/tailscale.nix).";
    };

    signups = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether new accounts can sign up. On only until Riley's account exists.";
    };

    backupDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/backup/vaultwarden";
      description = "Where the nightly copy goes, on this computer.";
    };
  };

  config = lib.mkMerge [
    {
      # Vaultwarden: tailnet only. Declared even when off, so network/tailscale turns the
      # route off (tailscaled keeps a route until it is turned off).
      my.network.tailscale.routes = lib.mkOrder 550 [
        {
          port = 8222;
          on = cfg.enable;
        }
      ];
    }
    (lib.mkIf cfg.enable {
      # Homepage card (monitoring/homepage); the number keeps its place on the page.
      my.monitoring.homepage.cards.Infra = lib.mkOrder 540 [
        (hp.card "Vaultwarden" {
          icon = hp.icon "shield-key";
          href = hp.serve 8222;
          description = "Passwords";
          siteMonitor = hp.local 8222 "/alive";
        })
      ];

      # Phone alert when this stops answering (monitoring/whats-running).
      my.monitoring.whats-running.checks.Vaultwarden = {
        url = "http://127.0.0.1:8222/alive";
        unit = "vaultwarden.service";
      };

      services.vaultwarden = {
        enable = true;
        dbBackend = "sqlite";
        inherit (cfg) backupDir;
        domain = "${config.my.tailnetHost}:${toString cfg.port}";
        config = {
          ROCKET_ADDRESS = "127.0.0.1";
          ROCKET_PORT = cfg.port;
          SIGNUPS_ALLOWED = cfg.signups;
        };
      };

      systemd = {
        # backup.sh stops if the folder is missing.
        tmpfiles.rules = [ "d ${cfg.backupDir} 0700 vaultwarden vaultwarden -" ];
        timers.backup-vaultwarden.timerConfig.OnCalendar = "04:45";
      };
    })
  ];
}
