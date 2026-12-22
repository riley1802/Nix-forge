# Restructure stage 5 (Dec 2026): the deletes, for good. Temporary.
# Runs once, on the deploy that adds it, after postgresql.service.
#
# Steps, in this order:
#   1. Check everything that will be deleted. Each folder is a plain folder
#      (no link), nothing has it or a file in it open, nothing is mounted on
#      or from it (containers too), and no systemd unit names it. The database
#      "information" has no connection, no large object and no row except its
#      one schema version. Any failed check stops the unit; nothing changes.
#   2. Drop the database "information". Its role stays.
#   3. Delete the folders listed below. The two caches in the home folder are
#      deleted as their owner, not as root.
#   4. Write /var/lib/restructure-deletes/done. With that file there, the unit
#      does nothing, so a cache that was rebuilt since is left alone.
#
# Exact names, no wildcards. Safe to run twice. There is no copy and no way
# back (Riley's yes, Dec 22 2026, after being shown what the old research
# database held). The voice's and MiniCPM-OCR's own uv caches under /var/lib
# are in use and are not touched.
# Removed again from the config by a later restructure pull request.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.system.restructure-deletes;
  pg = config.services.postgresql;
  home = config.users.users.${config.my.user}.home;
  db = "information";
  # Left by removed services (Homarr, Homelable, Netdata, Open Terminal,
  # Docker, the research data platform), the old login screen (LightDM) and a
  # one-off voice test.
  systemDirs = [
    "/var/lib/homarr"
    "/var/lib/homelable"
    "/var/lib/netdata"
    "/var/lib/open-terminal"
    "/var/lib/docker"
    "/var/lib/research-postgresql"
    "/var/lib/lightdm"
    "/var/lib/lightdm-data"
    "/var/lib/jarvis-voice-samples"
  ];
  userDirs = [
    "${home}/.cache/uv"
    "${home}/.cache/pip"
  ];
in
{
  options.my.system.restructure-deletes.enable =
    lib.mkEnableOption "the one-time restructure deletes of old folders, caches and the information database";

  config = lib.mkIf cfg.enable {
    systemd.services.restructure-deletes = {
      description = "Restructure: one-time delete of old folders, caches and the information database";
      after = [ "postgresql.service" ];
      requires = [ "postgresql.service" ];
      wantedBy = [ "multi-user.target" ];
      path = [
        pg.package
        pkgs.coreutils
        pkgs.util-linux
        pkgs.gnugrep
        pkgs.gawk
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        StateDirectory = "restructure-deletes";
      };
      script = ''
        set -euo pipefail
        say() { echo "restructure-deletes: $*"; }
        refuse() { say "refusing: $*. Nothing changed."; exit 1; }
        q() { runuser -u postgres -- psql -h /run/postgresql -X -q -tA -v ON_ERROR_STOP=1 "$@"; }

        done_mark=/var/lib/restructure-deletes/done
        if [ -e "$done_mark" ]; then say "already done, nothing to do"; exit 0; fi

        system_dirs=(${lib.escapeShellArgs systemDirs})
        user_dirs=(${lib.escapeShellArgs userDirs})

        # ---- every check first; nothing changes until all of them pass ----
        # "program<TAB>path" for every file, folder or mapping a process holds.
        held=$(
          for proc in /proc/[0-9]*; do
            comm=$(cat "$proc/comm" 2>/dev/null) || continue
            {
              readlink "$proc/cwd" "$proc/root" "$proc/exe" "$proc"/fd/* 2>/dev/null || true
              awk 'NF >= 6 { sub(/^([^ ]+ +){5}/, ""); print }' "$proc/maps" 2>/dev/null || true
            } | awk -v c="$comm" '/^\// { print c "\t" $0 }'
          done
        )
        # Every process's mounts, so a container's bind mount counts too.
        mounts=$(cat /proc/[0-9]*/mountinfo 2>/dev/null | sort -u || true)

        for p in "''${system_dirs[@]}" "''${user_dirs[@]}"; do
          [ -e "$p" ] || [ -L "$p" ] || continue
          [ -d "$p" ] && [ ! -L "$p" ] || refuse "$p is not a plain folder"
          [ "$(realpath -e -- "$p")" = "$p" ] || refuse "$p is reached through a link"
          by=$(awk -F '\t' -v p="$p" '$2 == p || index($2, p "/") == 1 { print $1; exit }' <<<"$held")
          [ -z "$by" ] || refuse "$p is in use by $by"
          at=$(awk -v p="$p" '$4 == p || index($4, p "/") == 1 { print; exit }' <<<"$mounts")
          [ -z "$at" ] || refuse "$p is mounted somewhere"
          at=$(awk -v p="$p" '$5 == p || index($5, p "/") == 1 { print $5; exit }' /proc/self/mountinfo)
          [ -z "$at" ] || refuse "something is mounted on $at"
          units=$(grep -RslE -- "$p([^A-Za-z0-9_.-]|\$)" /etc/systemd/system/ /etc/systemd/user/ || true)
          [ -z "$units" ] || refuse "a systemd unit names $p"
          case "$p" in
            /var/lib/*)
              units=$(grep -RslE -- "^StateDirectory=(.* )?''${p#/var/lib/}([ :/]|\$)" /etc/systemd/system/ /etc/systemd/user/ || true)
              [ -z "$units" ] || refuse "a systemd unit keeps its state in $p"
              ;;
          esac
        done

        has_db=$(q -d postgres -c "SELECT count(*) FROM pg_database WHERE datname = '${db}'")
        if [ "$has_db" = 1 ]; then
          n=$(q -d postgres -c "SELECT count(*) FROM pg_stat_activity WHERE datname = '${db}' AND backend_type = 'client backend'")
          [ "$n" = 0 ] || refuse "$n connection(s) to the database ${db}"
          rows=$(q -d ${db} -c "SELECT n.nspname || '.' || c.relname || ' ' ||
              (xpath('/row/c/text()', query_to_xml(format('SELECT count(*) AS c FROM %I.%I', n.nspname, c.relname), false, true, ''')))[1]::text
            FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE c.relkind IN ('r', 'm') AND n.nspname NOT IN ('pg_catalog', 'information_schema') AND n.nspname NOT LIKE 'pg_toast%'")
          extra=$(awk '$2 > ($1 == "catalog.schema_version" ? 1 : 0)' <<<"$rows")
          [ -z "$extra" ] || refuse "the database ${db} holds rows now"
          n=$(q -d ${db} -c "SELECT count(*) FROM pg_largeobject_metadata")
          [ "$n" = 0 ] || refuse "the database ${db} holds large objects now"
        fi
        say "all checks passed"

        # ---- the database ----
        if [ "$has_db" = 1 ]; then
          q -d postgres -c 'DROP DATABASE ${db}'
          say "dropped the database ${db}"
        else
          say "database ${db}: already gone"
        fi

        # ---- the folders ----
        for p in "''${system_dirs[@]}"; do
          if [ ! -e "$p" ]; then say "$p: already gone"; continue; fi
          size=$(du -sxh -- "$p" | cut -f1)
          rm -rf --one-file-system -- "$p"
          say "deleted $p ($size)"
        done
        for p in "''${user_dirs[@]}"; do
          if [ ! -e "$p" ]; then say "$p: already gone"; continue; fi
          size=$(du -sxh -- "$p" | cut -f1)
          runuser -u ${config.my.user} -- rm -rf --one-file-system -- "$p"
          say "deleted $p ($size)"
        done

        touch "$done_mark"
        say "done"
      '';
    };
  };
}
