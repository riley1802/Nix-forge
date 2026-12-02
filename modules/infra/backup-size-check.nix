# One-time, read-only check before backups are built: how big each folder
# a backup could hold is, and how much room Google Drive has left. Riley
# said yes on Dec 2. It writes its numbers to its own journal
# (journalctl -u backup-size-check), changes no file but its own `done`
# marker, and leaves Riley's rclone config untouched: rclone reads a copy
# in a private runtime folder, so a refreshed sign-in token is never
# written back. Remove this module once the numbers have been read.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.infra.backup-size-check;
  rcloneConf = "/home/${config.my.user}/.config/rclone/rclone.conf";
  pg = config.services.postgresql;
in
{
  options.my.infra.backup-size-check.enable =
    lib.mkEnableOption "the one-time, read-only backup size check";

  config = lib.mkIf cfg.enable {
    systemd.services.backup-size-check = {
      description = "One-time, read-only size check for planning backups";
      after = [
        "network-online.target"
        "local-fs.target"
        "postgresql.service"
      ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      unitConfig.ConditionPathExists = "!/var/lib/backup-size-check/done";
      path = [
        pkgs.coreutils
        pkgs.findutils
        pkgs.util-linux
        pkgs.rclone
        pkgs.gawk
      ];
      # rclone keeps its own files under HOME; point it at the private folder.
      environment.HOME = "/run/backup-size-check";
      serviceConfig = {
        # exec, not oneshot: a deploy doesn't wait for the folders to be read.
        Type = "exec";
        StateDirectory = "backup-size-check";
        RuntimeDirectory = "backup-size-check";
        RuntimeDirectoryMode = "0700";
        # Read-only everywhere except its own folders.
        ProtectSystem = "strict";
        ReadWritePaths = [
          "/var/lib/backup-size-check"
          "/run/backup-size-check"
        ];
        Nice = 19;
        IOSchedulingClass = "idle";
        ExecStart = pkgs.writeShellScript "backup-size-check" ''
          set -u
          size() { du -sb --one-file-system "$@" 2>/dev/null | awk '{printf "%8.2f GB  %s\n", $1/1e9, $2}'; }
          files() { printf 'files: %s in %s\n' "$(find "$1" -xdev -type f 2>/dev/null | wc -l)" "$1"; }

          echo "== disks"
          df -h --output=target,size,used,avail /vault /data /mnt/game-drive / 2>/dev/null

          echo "== /vault (the media folder is the game drive, left out)"
          for d in /vault/*; do [ "$d" = /vault/media ] || size "$d"; done
          echo "== /vault/immich"
          size /vault/immich/*
          files /vault/immich
          echo "== music copied to Drive nightly"
          size /vault/media/library/music

          echo "== service data under /var/lib"
          size /var/lib/* /var/lib/private/*

          echo "== Postgres databases"
          ${
            if pg.enable then
              ''
                setpriv --reuid=postgres --regid=postgres --init-groups \
                  ${pg.package}/bin/psql -h /run/postgresql -d postgres -Atc \
                  "select datname, round(pg_database_size(datname)/1e9, 3) || ' GB' from pg_database where not datistemplate order by 1"
              ''
            else
              "echo 'Postgres is off'"
          }

          echo "== home folder (total only)"
          size /home/${config.my.user}
          echo "== /data (total only)"
          size /data

          echo "== Google Drive"
          if [ -r ${rcloneConf} ]; then
            cp ${rcloneConf} "$RUNTIME_DIRECTORY/rclone.conf"
            conf="$RUNTIME_DIRECTORY/rclone.conf"
            echo "remotes: $(rclone listremotes --config "$conf" | tr '\n' ' ')"
            timeout 120 rclone about gdrive: --config "$conf"
            echo "-- the Lidarr music folder in Drive"
            timeout 600 rclone size gdrive:Lidarr --config "$conf"
          else
            echo "rclone config not found"
          fi

          touch "$STATE_DIRECTORY/done"
          echo "== done"
        '';
      };
    };
  };
}
