# One-time safety copy for the move to NixOS 26.11: databases first, new apps after.
#
# Some apps in 26.11 rewrite their database the first time they start, and the
# older version can't read it afterwards. A NixOS rollback brings back the old
# programs, not the old data, and this desktop has no other backup. So before
# any of these apps starts on 26.11, this copies its data to
# /var/backup/before-nixos-26.11 (root only).
#
# - Runs once, before the apps below; the file "done" in that folder stops
#   later runs.
# - If the copy fails (disk full, bad database), those apps stay down and their
#   data stays untouched. The deploy report then names the failed unit.
# - The Postgres databases (Immich, FreshRSS) are dumped as text. They sort text
#   with the system's C library, which also moves to a new version, so a second
#   unit (postgres-indexes-2611) rebuilds their text indexes once.
#   https://www.postgresql.org/docs/17/sql-alterdatabase.html (Notes)
#
# Restoring: docs/guides/nixos-26-11.md. Once 26.11 has run fine for a while,
# delete this file, then /var/backup/before-nixos-26.11 by hand.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  dir = "/var/backup/before-nixos-26.11";
  inherit (config) my;

  # unit -> what to copy. Apps with DynamicUser live under /var/lib/private.
  # Left out of the copy: things the app can make or fetch again.
  apps =
    lib.optionalAttrs my.media.jellyfin.enable {
      jellyfin = {
        path = "/var/lib/jellyfin";
        skip = [
          "/log"
          "/metadata"
          "/transcodes"
          "/data/attachments"
          "/data/subtitles"
          "/data/trickplay"
        ];
      };
    }
    // lib.optionalAttrs my.apps.n8n.enable { n8n.path = "/var/lib/private/n8n"; }
    // lib.optionalAttrs my.apps.vaultwarden.enable { vaultwarden.path = "/var/lib/vaultwarden"; }
    // lib.optionalAttrs my.apps.ntfy.enable { ntfy-sh.path = "/var/lib/private/ntfy-sh"; }
    // lib.optionalAttrs my.media.prowlarr.enable { prowlarr.path = "/var/lib/private/prowlarr"; }
    // lib.optionalAttrs my.media.seerr.enable { seerr.path = "/var/lib/private/seerr"; }
    // lib.optionalAttrs my.media.bazarr.enable { bazarr.path = "/var/lib/bazarr"; }
    // lib.optionalAttrs my.media.qbittorrent.enable { qbittorrent.path = "/var/lib/qBittorrent"; };

  copyApp = name: app: ''
    copy_app ${name} ${app.path} ${lib.escapeShellArgs (map (s: "--exclude=${s}") (app.skip or [ ]))}
  '';

  # Goes next to the copy, because this module is gone after a rollback. Plain sh
  # and the system's own tools, so it doesn't depend on store paths either.
  restore = pkgs.writeText "restore" ''
    #!/bin/sh
    # Puts app data from before NixOS 26.11 back. Only after going back to 26.05.
    #   pkexec sh ${dir}/restore jellyfin bazarr
    # Name only the apps that broke: each one loses what it saved since the move.
    # The newer files are kept in ${dir}/newer.
    set -eu
    PATH=/run/current-system/sw/bin
    here=${dir}
    if nixos-version | grep -q '^26\.11'; then
      echo "This desktop still runs NixOS 26.11. Go back to 26.05 first." >&2
      exit 1
    fi
    if [ $# -eq 0 ]; then
      echo "Name the apps to put back: ${lib.concatStringsSep " " (lib.attrNames apps)}" >&2
      exit 1
    fi
    for app in "$@"; do
      [ -d "$here/$app" ] || { echo "There is no copy of $app in $here." >&2; exit 1; }
    done
    for app in "$@"; do
      case "$app" in
    ${
      lib.concatStrings (lib.mapAttrsToList (name: app: "    ${name}) data=${app.path} ;;\n") apps)
    }  esac
      systemctl stop "$app.service"
      (cd "$here/$app" && find . -type f) | while IFS= read -r file; do
        for f in "$file" "$file-wal" "$file-shm"; do
          if [ -e "$data/$f" ]; then
            mkdir -p "$here/newer/$app/$(dirname "$f")"
            mv -f "$data/$f" "$here/newer/$app/$f"
          fi
        done
      done
      cp -a "$here/$app/." "$data/"
      systemctl reset-failed "$app.service" 2>/dev/null || true
      systemctl start "$app.service"
      echo "$app: data from before 26.11 is back"
    done
  '';

  script = pkgs.writeShellApplication {
    name = "before-nixos-2611";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.findutils
      pkgs.gawk
      pkgs.rsync
      pkgs.sqlite
      pkgs.util-linux
      pkgs.zstd
    ]
    ++ lib.optional config.services.postgresql.enable config.services.postgresql.package;
    text = ''
      umask 077
      mkdir -p ${dir}

      copy_app() {
        local name="$1" src="$2"
        shift 2
        if [ ! -d "$src" ]; then
          echo "$name: no data in $src yet, nothing to copy"
          return
        fi

        local need free
        need="$(rsync -a --dry-run --stats "$@" "$src/" /nonexistent/ \
          | awk '/^Total file size/ { gsub(/[^0-9]/, "", $4); print $4 }')"
        free="$(df --output=avail -B1 ${dir} | tail -n 1)"
        # Always leave 5 GB free.
        if [ "$((need + 5000000000))" -gt "$free" ]; then
          echo "$name: needs $((need / 1000000)) MB, but only $((free / 1000000)) MB is free. Nothing was changed." >&2
          exit 1
        fi

        rsync -a --delete "$@" "$src/" "${dir}/$name/"

        # SQLite files again through SQLite itself, so a copy is whole even if
        # the app was still running. Then check the copy can be read.
        find "$src" -type f \( -name '*.db' -o -name '*.sqlite' -o -name '*.sqlite3' \) -print0 \
          | while IFS= read -r -d "" db; do
            copy="${dir}/$name/''${db#"$src"/}"
            [ -e "$copy" ] || continue
            [ "$(head -c 15 "$db")" = "SQLite format 3" ] || continue
            rm -f "$copy" "$copy-wal" "$copy-shm"
            sqlite3 "$db" ".timeout 30000" ".backup '$copy'"
            # sqlite3 made that file as root; the app has to own it after a restore.
            chown --reference="$db" "$copy"
            chmod --reference="$db" "$copy"
            result="$(sqlite3 "$copy" 'PRAGMA quick_check;')"
            if [ "$result" != ok ]; then
              echo "$name: $db: $result" >&2
              exit 1
            fi
            echo "$name: ''${db#"$src"/} copied, quick_check ok"
          done
        echo "$name: $((need / 1000000)) MB copied from $src"
      }

      ${lib.concatStrings (lib.mapAttrsToList copyApp apps)}
      ${lib.optionalString config.services.postgresql.enable ''
        runuser -u postgres -- pg_dumpall | zstd -q -f -o ${dir}/postgres.sql.zst
        zstd -q -t ${dir}/postgres.sql.zst
        echo "postgres: every database dumped"
      ''}
      install -m 0700 ${restore} ${dir}/restore
      date --iso-8601=seconds > ${dir}/done
      echo "All copied to ${dir}"
    '';
  };

  # Its own unit, and no "done" file: PostgreSQL reports the C library it is
  # running with, so this finds nothing to do until the 26.11 server is the one
  # running. After a live switch that is only the case from the next restart on:
  # in the VM test the old server came back mid-switch every time, pulled up by
  # the FreshRSS feed updater before systemd had read the new units.
  collation = pkgs.writeShellApplication {
    name = "postgres-indexes-2611";
    runtimeInputs = [ config.services.postgresql.package ];
    text = ''
      psql -d postgres -AtXc "
        select datname from pg_database
        where datallowconn
          and datcollversion is distinct from pg_database_collation_actual_version(oid)" \
        | while IFS= read -r db; do
          # Only indexes that sort text; Immich's vector indexes don't.
          psql -d "$db" -Xq -v ON_ERROR_STOP=1 -v db="$db" <<'SQL'
      set client_min_messages = error;
      select format('reindex index %I.%I', n.nspname, c.relname)
        from pg_index i
        join pg_class c on c.oid = i.indexrelid
        join pg_namespace n on n.oid = c.relnamespace
        where c.relkind = 'i'
          and n.nspname !~ '^pg_'
          and i.indcollation::text ~ '[1-9]'
      \gexec
      alter database :"db" refresh collation version;
      SQL
          echo "$db: text indexes rebuilt for the new C library"
        done
    '';
  };

  units = map (name: "${name}.service") (lib.attrNames apps);
  pgUsers =
    lib.optionals my.apps.immich.enable [
      "immich-server.service"
    ]
    ++ lib.optionals my.apps.freshrss.enable [
      "freshrss-config.service"
      "freshrss-updater.service"
      "phpfpm-freshrss.service"
    ];
in
{
  systemd.services = {
    before-nixos-2611 = {
      description = "One-time copy of app data before the first start on NixOS 26.11";
      # A later deploy must not run it again; restarting it would also restart
      # every app that requires it.
      restartIfChanged = false;
      after = lib.optional config.services.postgresql.enable "postgresql.target";
      requires = lib.optional config.services.postgresql.enable "postgresql.target";
      before = units ++ pgUsers;
      requiredBy = units ++ pgUsers;
      unitConfig.ConditionPathExists = "!${dir}/done";
      serviceConfig = {
        Type = "oneshot";
        # A big library can take a while to copy.
        TimeoutStartSec = "2h";
        ExecStart = lib.getExe script;
      };
    };

    # It starts the media apps, so it waits for the copy too; 5 minutes may be short.
    media-stack-boot = lib.mkIf my.media.media.enable {
      serviceConfig.TimeoutStartSec = lib.mkForce "2h";
    };

    postgres-indexes-2611 = lib.mkIf (config.services.postgresql.enable && pgUsers != [ ]) {
      description = "Rebuild PostgreSQL text indexes after the C library changed";
      restartIfChanged = false;
      after = [
        "postgresql.target"
        "before-nixos-2611.service"
      ];
      requires = [ "postgresql.target" ];
      before = pgUsers;
      requiredBy = pgUsers;
      serviceConfig = {
        Type = "oneshot";
        User = "postgres";
        TimeoutStartSec = "2h";
        ExecStart = lib.getExe collation;
      };
    };
  };
}
