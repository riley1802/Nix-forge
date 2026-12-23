# The wipe of everything Cassini left on this desktop. Temporary.
#
# Cassini was taken off on Riley's ask (Dec 22 2026), and he asked for its
# saved data to be deleted too, except one thing: the messages he sent it are
# copied into a file first, as test questions for a later assistant. This runs
# once, on the deploy that adds it. There is no other copy and no way back.
#
# What stays: the file "keep" below, in his home folder, readable only by him.
# One JSON object per line: id, chat, channel, at, text. Only his own
# messages; no replies, tasks, health logs or memory files.
#
# What goes, by exact name, no wildcards:
#   - the Postgres database "cassini" (chats, tasks, schedule, health logs,
#     cards, sign-in, and Cassini's memory files) and its role "cassini"
#   - the Postgres tablespace "cassini_index" and its folder
#   - the folders in systemDirs and emptyDirs below
#
# Steps, in this order:
#   1. Check everything first. /data is mounted. Nobody is connected to the
#      database. No other database keeps anything in the tablespace, and the
#      role owns nothing outside the database. Each folder is a plain folder,
#      nothing has it open, nothing is mounted on or from it, and no unit
#      names it. The folders in emptyDirs hold no file: Cassini never wrote
#      there, so a file in one would be somebody else's. Any failed check
#      stops the unit, the deploy report turns red, and nothing has changed.
#   2. Copy his messages into the file, if it isn't there yet. Then read the
#      file back and compare every message with the database: same number, same
#      ids, times and words. If anything differs, stop; nothing is erased.
#   3. Drop the database, then the tablespace, then the role.
#   4. Delete the folders.
#   5. Check that all of it is gone and that every other database is still
#      there, then write the done mark. With the mark there it does nothing.
# If it is cut off halfway, the next start carries on from where it was.
#
# Immich, FreshRSS and everything else in the shared Postgres are not touched.
#
# postgresql.service runs with ProtectSystem=strict, so the server needs
# write access to the tablespace folder to drop it. The leading "-" lets
# Postgres start when the folder or /data is gone.
#
# A later pull request removes this file. Guide: docs/guides/cassini-removed.md.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.system.cassini-leftovers;
  pg = config.services.postgresql;
  db = "cassini";
  role = "cassini";
  tablespace = "cassini_index";
  indexDir = "/data/postgres-index";
  # Cassini's own service folders: models, Python environments, logs, router
  # corrections, the copy made before the Dec 2026 rename, the release runner.
  systemDirs = [
    "/var/lib/cassini-knowledge"
    "/var/lib/cassini-voice"
    "/var/lib/message-router"
    "/var/lib/minicpm-ocr"
    "/var/lib/cassini-move"
    "/var/lib/github-runner/cassini"
    "/var/log/github-runner/cassini"
  ];
  keep = "${config.users.users.${config.my.user}.home}/cassini-my-messages.jsonl";
  # Made for Cassini and never used by it.
  emptyDirs = [
    "/data/knowledge"
    "/data/cache"
  ];
in
{
  options.my.system.cassini-leftovers.enable =
    lib.mkEnableOption "the one-time wipe of what Cassini left on this desktop";

  config = lib.mkIf cfg.enable {
    systemd.services.postgresql.serviceConfig.ReadWritePaths = [ "-${indexDir}" ];

    systemd.services.cassini-wipe = {
      description = "One-time wipe of Cassini's database and folders";
      after = [ "postgresql-setup.service" ];
      requires = [ "postgresql-setup.service" ];
      wantedBy = [ "multi-user.target" ];
      unitConfig.RequiresMountsFor = [ "/data" ];
      path = [
        pg.package
        pkgs.bash
        pkgs.coreutils
        pkgs.findutils
        pkgs.gawk
        pkgs.gnugrep
        pkgs.gnused
        pkgs.util-linux
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        StateDirectory = "cassini-wipe";
      };
      script = ''
        set -euo pipefail
        say() { echo "cassini-wipe: $*"; }
        told=
        erased="Nothing was erased."
        refuse() { say "refusing: $*. Nothing was erased."; told=1; exit 1; }
        # No silent stop: a command that fails anywhere below ends up here.
        trap 'rc=$?; [ "$rc" = 0 ] || [ -n "$told" ] || say "stopped by an error (code $rc). $erased"' EXIT
        q() { runuser -u postgres -- psql -h /run/postgresql -X -q -tA -v ON_ERROR_STOP=1 -d "''${2:-postgres}" -c "$1"; }
        as_owner() { runuser -u ${config.my.user} -- "$@"; }
        others() { q "SELECT datname FROM pg_database WHERE datname <> '${db}' ORDER BY 1"; }

        done_mark=/var/lib/cassini-wipe/done
        if [ -e "$done_mark" ]; then say "already done, nothing to do"; exit 0; fi

        system_dirs=(${lib.escapeShellArgs systemDirs})
        empty_dirs=(${lib.escapeShellArgs emptyDirs})

        # ---- every check first; nothing changes until all of them pass ----
        mountpoint -q /data || refuse "/data is not mounted"

        has_db=$(q "SELECT count(*) FROM pg_database WHERE datname = '${db}'")
        has_space=$(q "SELECT count(*) FROM pg_tablespace WHERE spcname = '${tablespace}'")
        has_role=$(q "SELECT count(*) FROM pg_roles WHERE rolname = '${role}'")
        n=$(q "SELECT count(*) FROM pg_stat_activity WHERE datname = '${db}' AND backend_type = 'client backend'")
        [ "$n" = 0 ] || refuse "$n connection(s) to the database ${db}"
        if [ "$has_space" = 1 ]; then
          at=$(q "SELECT pg_tablespace_location(oid) FROM pg_tablespace WHERE spcname = '${tablespace}'")
          [ "$at" = ${indexDir} ] || refuse "the tablespace ${tablespace} is not in ${indexDir}"
          n=$(q "SELECT count(*) FROM pg_tablespace t, pg_tablespace_databases(t.oid) d
            WHERE t.spcname = '${tablespace}'
              AND d NOT IN (SELECT oid FROM pg_database WHERE datname = '${db}')")
          [ "$n" = 0 ] || refuse "another database uses the tablespace ${tablespace}"
        fi
        if [ "$has_role" = 1 ]; then
          # Everything that hangs on the role, except the database, what is in
          # it, and the tablespace.
          n=$(q "SELECT count(*) FROM pg_shdepend s JOIN pg_roles r ON r.oid = s.refobjid
            WHERE s.refclassid = 'pg_authid'::regclass AND r.rolname = '${role}'
              AND s.dbid NOT IN (SELECT oid FROM pg_database WHERE datname = '${db}')
              AND NOT (s.classid = 'pg_database'::regclass
                AND s.objid IN (SELECT oid FROM pg_database WHERE datname = '${db}'))
              AND NOT (s.classid = 'pg_tablespace'::regclass
                AND s.objid IN (SELECT oid FROM pg_tablespace WHERE spcname = '${tablespace}'))")
          [ "$n" = 0 ] || refuse "the role ${role} holds $n thing(s) outside its database"
        fi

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
        mounts=$(cat /proc/[0-9]*/mountinfo 2>/dev/null | sort -u || true)
        for p in "''${system_dirs[@]}" "''${empty_dirs[@]}"; do
          [ -e "$p" ] || [ -L "$p" ] || continue
          [ -d "$p" ] && [ ! -L "$p" ] || refuse "$p is not a plain folder"
          [ "$(realpath -e -- "$p")" = "$p" ] || refuse "$p is reached through a link"
          by=$(awk -F '\t' -v p="$p" '$2 == p || index($2, p "/") == 1 { print $1; exit }' <<<"$held")
          [ -z "$by" ] || refuse "$p is in use by $by"
          # Mounts of the folder itself, in any process's view: a container or a
          # service that has it bound in. Compared by disk and path on that disk.
          read -r disk top < <(findmnt -nro MAJ:MIN,TARGET -T "$p")
          rel=''${p#"''${top%/}"}
          at=$(awk -v d="$disk" -v r="$rel" -v p="$p" '
            ($3 == d && ($4 == r || index($4, r "/") == 1)) || $5 == p || index($5, p "/") == 1 { print $5; exit }' \
            <<<"$mounts")
          [ -z "$at" ] || refuse "$p is mounted on $at"
          units=$(grep -RslE -- "$p([^A-Za-z0-9_.-]|\$)" /etc/systemd/system/ /etc/systemd/user/ || true)
          [ -z "$units" ] || refuse "a systemd unit names $p"
          case "$p" in
            /var/lib/*)
              units=$(grep -RslE -- "^StateDirectory=(.* )?''${p#/var/lib/}([ :/]|\$)" /etc/systemd/system/ /etc/systemd/user/ || true)
              [ -z "$units" ] || refuse "a systemd unit keeps its state in $p"
              ;;
          esac
        done
        for p in "''${empty_dirs[@]}"; do
          [ -e "$p" ] || continue
          n=$(find "$p" ! -type d | wc -l)
          [ "$n" = 0 ] || refuse "$p holds $n file(s) that Cassini did not write"
        done
        before=$(others)

        # ---- his messages, into a file only he can read ----
        keep=${lib.escapeShellArg keep}
        if [ "$has_db" = 1 ]; then
          if [ ! -e "$keep" ]; then
            as_owner sh -c 'umask 077; cat > "$1"' sh "$keep.part" < <(
              q "SELECT json_build_object('id', id, 'chat', chat_id, 'channel', channel_id, 'at', created_at, 'text', text)
                FROM messages WHERE author = 'riley' ORDER BY created_at, id" ${db} \
                && echo end
            )
            # The last line proves the copy was not cut short.
            [ "$(as_owner tail -n 1 -- "$keep.part")" = end ] || refuse "the copy of the messages was cut short"
            as_owner sed -i '$d' "$keep.part"
            as_owner mv -T -- "$keep.part" "$keep"
          fi
          [ -f "$keep" ] && [ ! -L "$keep" ] || refuse "$keep is not a plain file"
          [ "$(stat -c '%U %a' -- "$keep")" = "${config.my.user} 600" ] || refuse "$keep is not private to ${config.my.user}"
          want=$(q "SELECT count(*) FROM messages WHERE author = 'riley'" ${db})
          lines=$(wc -l < "$keep")
          # An error here would quote a message, so neither psql nor the server
          # may write it to the journal.
          same=$(
            runuser -u postgres -- env PGOPTIONS="-c log_min_messages=fatal" psql -h /run/postgresql -X -q -tA -v ON_ERROR_STOP=1 -d ${db} -c "
              CREATE TEMP TABLE kept (j json)" -c "
              COPY kept FROM STDIN WITH (FORMAT csv, QUOTE E'\x01', DELIMITER E'\x02')" -c "
              SELECT count(DISTINCT m.id) FROM kept k JOIN messages m
                ON m.id = (k.j->>'id')::uuid AND m.text = k.j->>'text' AND m.created_at = (k.j->>'at')::timestamptz
              WHERE m.author = 'riley'" < "$keep" 2>/dev/null
          ) || refuse "$keep could not be read back and compared"
          [ "$lines" = "$want" ] && [ "$same" = "$want" ] \
            || refuse "$keep has $lines message(s), $same the same as in the database, which has $want"
          say "copied and checked: $want message(s) in $keep"
        else
          # Cut off after the database went: the file has to be there.
          [ -f "$keep" ] || refuse "the database is gone and $keep is not there"
        fi
        say "all checks passed"

        # ---- Postgres ----
        erased="Part of it may be erased; the next start carries on."
        if [ "$has_db" = 1 ]; then
          size=$(q "SELECT pg_size_pretty(pg_database_size('${db}'))")
          q "DROP DATABASE ${db}"
          say "dropped the database ${db} ($size)"
        fi
        if [ "$has_space" = 1 ]; then
          q "DROP TABLESPACE ${tablespace}"
          say "dropped the tablespace ${tablespace}"
        fi
        if [ "$has_role" = 1 ]; then
          q "DROP ROLE ${role}"
          say "dropped the role ${role}"
        fi

        # ---- the folders ----
        # Postgres emptied this one; rmdir fails if anything is still in it.
        if [ -d ${indexDir} ]; then
          rmdir ${indexDir}
          say "deleted ${indexDir}"
        fi
        for p in "''${system_dirs[@]}" "''${empty_dirs[@]}"; do
          if [ ! -e "$p" ]; then say "$p: not there"; continue; fi
          size=$(du -sxh -- "$p" | cut -f1)
          rm -rf --one-file-system -- "$p"
          say "deleted $p ($size)"
        done

        # ---- look again ----
        left=$(q "SELECT (SELECT count(*) FROM pg_database WHERE datname = '${db}')
          + (SELECT count(*) FROM pg_tablespace WHERE spcname = '${tablespace}')
          + (SELECT count(*) FROM pg_roles WHERE rolname = '${role}')")
        [ "$left" = 0 ] || { say "something of Cassini's is still in Postgres"; exit 1; }
        for p in ${indexDir} "''${system_dirs[@]}" "''${empty_dirs[@]}"; do
          [ ! -e "$p" ] || { say "$p is still there"; exit 1; }
        done
        [ "$(others)" = "$before" ] || { say "the list of other databases changed"; exit 1; }
        [ -f "$keep" ] || { say "$keep is not there"; exit 1; }
        say "other databases, untouched: $(paste -sd ' ' <<<"$before")"

        touch "$done_mark"
        say "done"
      '';
    };
  };
}
