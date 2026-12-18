# Nightly backup of the desktop to Google Drive: restic, through rclone.
#
# Riley's picks (Dec 2), one topic at a time:
# - What goes in: Immich (all of it, thumbs and encoded video too), a fresh
#   dump of every Postgres database, the settings of Sonarr, Radarr, Lidarr,
#   Jellyfin and Grafana, /var/lib/private (n8n and the other DynamicUser
#   services), and his home folder. About 289 GB on Dec 2. Left out: the
#   music library (lidarr-drive already copies it to Drive) and
#   /vault/home-backup. Vaultwarden's nightly copy joins when it is on;
#   Paperless joins when it is built.
# - Immich keeps running. The database is dumped first, then restic reads
#   the files (Immich's "database first, then files" order).
#   https://docs.immich.app/administration/backup-and-restore
# - Nightly at 05:00, after lidarr-drive (03:00) and the message router
#   (04:30). Persistent, so a night the desktop was off runs at next boot.
# - Keeps 7 daily, 4 weekly and 12 monthly snapshots (one year). Old
#   snapshots are forgotten and pruned after each backup.
# - After each backup: a structure check plus a read of 1% of the data.
#   https://restic.readthedocs.io/en/stable/045_working_with_repos.html
# - Drive sign-in: a new one with full Drive access, made with his own
#   Google client ID, that Lidarr's copy can share later.
#
# Off until both secrets exist (enable is in hosts/nixos/default.nix):
#   secrets/restic-password.age  the repository password, made by a command
#                                 that never shows it (README, "Backups")
#   secrets/rclone-drive.age     the Drive sign-in, made by drive-signin
# A failed run posts the last lines of its log to ntfy (alertTopic), as the
# "apps" user, like the deploy report. A good night sends nothing.
# Losing the restic password loses the backup, so the password is encrypted
# to more than one key (secrets/secrets.nix).
# https://restic.readthedocs.io/en/stable/030_preparing_a_new_repo.html
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.infra.backup;
  pg = config.services.postgresql;
  dumpDir = "/var/backup/postgresql";

  # Run from Riley's checkout (/etc/nixos). Asks for the client ID and
  # secret, opens Google's sign-in in the browser (rclone authorize), and
  # pipes the result straight into agenix, so nothing lands on disk in
  # plain text. The remote is "gdrive" with Drive's full scope. agenix
  # takes the file name as written in secrets.nix ("rclone-drive.age"),
  # relative to that file, not to the checkout.
  # https://rclone.org/remote_setup/
  # https://rclone.org/drive/#making-your-own-client-id
  driveSignin = pkgs.writeShellApplication {
    name = "drive-signin";
    runtimeInputs = [
      pkgs.rclone
      pkgs.gnused
    ];
    text = ''
      if [[ ! -f secrets/secrets.nix ]]; then
        echo "drive-signin: run it from your Nix-forge checkout (cd /etc/nixos)" >&2
        exit 1
      fi
      read -r -p "Google client ID: " id
      read -r -s -p "Google client secret (hidden): " secret
      echo
      for v in "$id" "$secret"; do
        if [[ -z "$v" || "$v" == *"'"* ]]; then
          echo "drive-signin: empty value or a quote in it; nothing was saved" >&2
          exit 1
        fi
      done
      echo "Opening Google's sign-in in your browser. Pick your account and allow access."
      out=$(rclone authorize drive "$id" "$secret")
      token=$(printf '%s\n' "$out" | sed -n '/^Paste the following into your remote machine --->$/{n;p;}')
      if [[ "$token" != "{"*"}" || "$token" == *"'"* ]]; then
        echo "drive-signin: rclone did not return a sign-in; nothing was saved" >&2
        exit 1
      fi
      printf "RCLONE_CONFIG_GDRIVE_CLIENT_ID='%s'\nRCLONE_CONFIG_GDRIVE_CLIENT_SECRET='%s'\nRCLONE_CONFIG_GDRIVE_TOKEN='%s'\n" \
        "$id" "$secret" "$token" |
        AGENIX_RULES=secrets/secrets.nix agenix -e rclone-drive.age
      echo "Saved secrets/rclone-drive.age. Commit and push it."
    '';
  };

  # Started by systemd when the backup unit fails (OnFailure). Posts the
  # last lines of that run's log to ntfy on this machine.
  # https://www.freedesktop.org/software/systemd/man/latest/systemd.unit.html#OnFailure=
  # https://docs.ntfy.sh/publish/
  backupAlert = pkgs.writeShellApplication {
    name = "backup-alert";
    runtimeInputs = [
      pkgs.curl
      pkgs.gnused
      pkgs.coreutils
      config.systemd.package
    ];
    text = ''
      token="$(sed -nE 's/^apps_token[[:space:]]*[=:][[:space:]]*//p' ${cfg.ntfyTokenFile} | head -n 1 | tr -d '\r\n')"
      if [[ -z "$token" ]]; then
        echo "backup-alert: no apps_token in ${cfg.ntfyTokenFile}" >&2
        exit 1
      fi
      unit=restic-backups-desktop.service
      run="$(systemctl show -p InvocationID --value "$unit")"
      log="$(journalctl --no-pager -o cat -n 8 "_SYSTEMD_INVOCATION_ID=$run" | tail -c 1500)"
      curl --fail --silent --show-error --max-time 15 --retry 3 \
        -H @<(printf 'Authorization: Bearer %s\n' "$token") \
        -H "Title: Desktop backup failed" \
        -H "Priority: high" \
        -H "Tags: warning" \
        --data-binary "''${log:-no log lines; see journalctl -u $unit}" \
        "${cfg.ntfyUrl}/${cfg.alertTopic}" > /dev/null
    '';
  };
in
{
  options.my.infra.backup = {
    enable = lib.mkEnableOption "the nightly restic backup to Google Drive";

    repository = lib.mkOption {
      type = lib.types.str;
      default = "rclone:gdrive:Backups/desktop";
      description = "restic repository: the rclone remote gdrive, folder Backups/desktop on Drive.";
    };

    paths = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        dumpDir
        "/vault/immich"
        "/var/lib/sonarr"
        "/var/lib/radarr"
        "/var/lib/lidarr"
        "/var/lib/jellyfin"
        "/var/lib/grafana"
        "/var/lib/private"
        "/home/${config.my.user}"
      ]
      # The nightly SQLite-safe copy (services/vaultwarden.nix), made at 04:45.
      ++ lib.optional config.my.services.vaultwarden.enable config.my.services.vaultwarden.backupDir
      # FreshRSS settings (articles and feeds are in Postgres, in the dump).
      ++ lib.optional config.my.services.freshrss.enable config.services.freshrss.dataDir
      # Cassini's /data (the knowledge folder), minus `exclude` below.
      ++ lib.optional config.my.services.cassini-data.enable "/data";
      defaultText = lib.literalExpression ''[ "/var/backup/postgresql" "/vault/immich" … "/home/''${config.my.user}" ]'';
      description = "What the backup copies. A missing path fails the run.";
    };

    exclude = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "/data/mail" # a copy of mail the provider still has
        "/data/postgres-index" # the search-index tablespace, rebuilt from the knowledge folder
        "/data/cache" # caches that can be rebuilt
      ];
      description = "Paths restic skips even when a folder above them is in `paths`.";
    };

    alertTopic = lib.mkOption {
      type = lib.types.str;
      description = "ntfy topic a failed run posts to. Nothing is sent when a run succeeds.";
    };

    ntfyUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://127.0.0.1:2586";
      description = "The ntfy server, on this machine.";
    };

    ntfyTokenFile = lib.mkOption {
      type = lib.types.str;
      default = "/run/agenix/ntfy-passwords";
      description = "File with the apps user's line `apps_token = ...` (modules/services/ntfy.nix).";
    };
  };

  config = lib.mkMerge [
    {
      # On before the backup is, so the sign-in can be made first.
      environment.systemPackages = [ driveSignin ];
    }

    (lib.mkIf cfg.enable {
      assertions = [
        {
          assertion = pg.enable;
          message = "infra/backup dumps Postgres, which is not on";
        }
      ];

      age.secrets.restic-password = {
        file = ../../secrets/restic-password.age;
        mode = "0400";
      };
      # KEY='value' lines (EnvironmentFile): client ID, client secret, token.
      age.secrets.rclone-drive = {
        file = ../../secrets/rclone-drive.age;
        mode = "0400";
      };

      # Module: nixos/modules/services/backup/restic.nix (nixpkgs 26.05).
      # It runs `backup`, then `forget --prune <pruneOpts>`, then
      # `check <checkOpts>`, as root, and adds the restic-desktop wrapper
      # for restores (`sudo restic-desktop snapshots`).
      services.restic.backups.desktop = {
        inherit (cfg) repository paths exclude;
        initialize = true;
        passwordFile = config.age.secrets.restic-password.path;
        environmentFile = config.age.secrets.rclone-drive.path;
        # The rest of the remote; the secret parts come from environmentFile.
        rcloneConfig = {
          type = "drive";
          scope = "drive";
        };
        # restic starts rclone itself; the module does not put it on PATH.
        extraOptions = [ "rclone.program=${lib.getExe pkgs.rclone}" ];
        backupPrepareCommand = ''
          set -euo pipefail
          install -d -m 0700 -o postgres -g postgres ${dumpDir}
          ${lib.getExe' pkgs.util-linux "runuser"} -u postgres -- \
            ${pg.package}/bin/pg_dumpall -h /run/postgresql -f ${dumpDir}/all.sql.tmp
          mv -f ${dumpDir}/all.sql.tmp ${dumpDir}/all.sql
        '';
        pruneOpts = [
          "--keep-daily 7"
          "--keep-weekly 4"
          "--keep-monthly 12"
        ];
        runCheck = true;
        checkOpts = [ "--read-data-subset=1%" ];
        timerConfig = {
          OnCalendar = "*-*-* 05:00:00";
          Persistent = true;
        };
      };

      systemd.services.restic-backups-desktop = {
        after = [ "postgresql.target" ];
        wants = [ "postgresql.target" ];
        unitConfig = {
          # Starts only once /vault (Immich) is mounted.
          RequiresMountsFor = [ "/vault" ];
          OnFailure = [ "backup-alert.service" ];
        };
      };

      systemd.services.backup-alert = {
        description = "Post a failed backup to ntfy";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe backupAlert;
        };
      };
    })
  ];
}
