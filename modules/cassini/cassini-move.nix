# One-time move for the Jarvis-to-Cassini rename (Dec 2026): database, role and voice folder. Temporary.
# Runs on the deploy that renames the hub and the voice, before anything uses
# the new names: after postgresql.service, before postgresql-setup (which
# would otherwise make an empty "cassini" database), the hub, the voice and
# the read-only role. The hub and the voice require it, so they don't start
# on a half-moved system.
#
# Steps, in this order (docs/guides/cassini-move.md has the way back):
#   1. Refuse if anything is connected to "jarvis". Take a full copy
#      (pg_dump custom format, plus the roles) into /var/lib/cassini-move,
#      root-only. Every check (connections, name clashes, the folder owner)
#      runs before the first change; a failed check changes nothing.
#   2. Restore the copy into the scratch database "cassini_move_check" and
#      compare its table list and exact row counts with the original. Stop
#      if anything differs.
#   3. Rename the database jarvis -> cassini and the role jarvis -> cassini,
#      and the folder /var/lib/jarvis-voice-tts -> /var/lib/cassini-voice
#      (same uid and gid, see cassini-hub.nix and cassini-voice.nix).
#   4. Compare tables and row counts of "cassini" with the copy again.
#   5. Drop only the scratch database. The copy stays.
#
# Exact names, no wildcards. Safe to run twice: a step that is already done
# is skipped. A failed check changes nothing and stops the unit. The journal
# gets the steps and totals only; table names and counts go to the root-only
# folder, never to a log GitHub sees.
# Removed again from the config by a later restructure pull request.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.cassini.cassini-move;
  pg = config.services.postgresql;
  dir = "/var/lib/cassini-move";
  oldDb = "jarvis";
  newDb = "cassini";
  oldRole = "jarvis";
  newRole = "cassini";
  scratch = "cassini_move_check";
  oldVoice = "/var/lib/jarvis-voice-tts";
  newVoice = "/var/lib/cassini-voice";
  voiceUid = 972;
  waitsForIt = [
    "postgresql-setup.service"
    "cassini-hub.service"
    "cassini-voice.service"
    "cassini-db-readonly.service"
    "cassini-index-tablespace.service"
  ];
in
{
  options.my.cassini.cassini-move.enable =
    lib.mkEnableOption "the one-time Jarvis-to-Cassini move of the database, role and voice folder";

  config = lib.mkIf cfg.enable {
    systemd.services = {
      cassini-move = {
        description = "Cassini rename: one-time move of the jarvis database, role and voice folder";
        after = [ "postgresql.service" ];
        requires = [ "postgresql.service" ];
        before = waitsForIt;
        wantedBy = [ "multi-user.target" ];
        path = [
          pg.package
          pkgs.coreutils
          pkgs.util-linux
          pkgs.diffutils
          pkgs.gawk
        ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          UMask = "0077";
        };
        script = ''
          set -euo pipefail
          say() { echo "cassini-move: $*"; }
          q() { runuser -u postgres -- psql -h /run/postgresql -X -q -tA -v ON_ERROR_STOP=1 "$@"; }
          one() { q -d postgres -c "$1"; }
          has_db() { [ "$(one "SELECT count(*) FROM pg_database WHERE datname = '$1'")" = 1 ]; }
          has_role() { [ "$(one "SELECT count(*) FROM pg_roles WHERE rolname = '$1'")" = 1 ]; }
          users_on() { one "SELECT count(*) FROM pg_stat_activity WHERE datname = '$1' AND backend_type = 'client backend' AND pid <> pg_backend_pid()"; }
          # Every table outside the system schemas with its exact row count.
          counts() {
            q -d "$1" -c "SELECT n.nspname || '.' || c.relname || ' ' ||
                (xpath('/row/c/text()', query_to_xml(format('SELECT count(*) AS c FROM %I.%I', n.nspname, c.relname), false, true, ''')))[1]::text
              FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
              WHERE c.relkind IN ('r', 'p') AND n.nspname NOT IN ('pg_catalog', 'information_schema') AND n.nspname NOT LIKE 'pg_toast%'
              ORDER BY 1"
          }
          summary() { echo "$(wc -l < "$1") tables, $(awk '{s += $2} END {print s + 0}' "$1") rows"; }

          refuse() { say "refusing: $*. Nothing changed."; exit 1; }
          tables_in() { q -d "$1" -c "SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE c.relkind IN ('r', 'p') AND n.nspname NOT IN ('pg_catalog', 'information_schema') AND n.nspname NOT LIKE 'pg_toast%'"; }
          # What a role owns or holds outside the database $2 (which is dropped first).
          role_holds() {
            one "SELECT count(*) FROM pg_shdepend d JOIN pg_roles r ON r.oid = d.refobjid
                 WHERE r.rolname = '$1'
                   AND d.dbid NOT IN (SELECT oid FROM pg_database WHERE datname = '$2')
                   AND NOT (d.classid = 'pg_database'::regclass AND d.objid IN (SELECT oid FROM pg_database WHERE datname = '$2'))"
          }

          # ---- every check first; nothing changes until all of them pass ----
          move_db=no
          if has_db ${oldDb}; then
            move_db=yes
            n=$(users_on ${oldDb})
            [ "$n" = 0 ] || refuse "$n connection(s) to ${oldDb}; stop what writes to it first"
            if has_db ${newDb}; then
              # postgresql-setup may have made an empty one on an earlier try.
              [ "$(tables_in ${newDb})" = 0 ] || refuse "both ${oldDb} and ${newDb} exist, and ${newDb} has tables"
              n=$(users_on ${newDb})
              [ "$n" = 0 ] || refuse "$n connection(s) to the empty ${newDb}"
            fi
          elif ! has_db ${newDb}; then
            refuse "neither ${oldDb} nor ${newDb} exists"
          fi
          move_role=no
          if has_role ${oldRole}; then
            move_role=yes
            if has_role ${newRole}; then
              [ "$(role_holds ${newRole} ${newDb})" = 0 ] || refuse "both roles ${oldRole} and ${newRole} exist, and ${newRole} owns or holds something besides the empty ${newDb}"
            fi
          elif ! has_role ${newRole}; then
            refuse "neither role ${oldRole} nor ${newRole} exists"
          fi
          move_voice=no
          if [ -e ${oldVoice} ]; then
            move_voice=yes
            [ ! -e ${newVoice} ] || refuse "both ${oldVoice} and ${newVoice} exist"
            [ "$(stat -c %u ${oldVoice})" = ${toString voiceUid} ] || refuse "${oldVoice} is not owned by uid ${toString voiceUid}"
          fi

          install -d -m 0700 -o root -g root ${dir}

          # ---- the database ----
          if [ $move_db = yes ]; then
            stamp=$(date +%Y%m%d-%H%M%S)
            say "1. full copy of ${oldDb} into ${dir} ($stamp)"
            runuser -u postgres -- pg_dump -h /run/postgresql -Fc -d ${oldDb} > "${dir}/${oldDb}-$stamp.dump"
            runuser -u postgres -- pg_dumpall -h /run/postgresql --roles-only > "${dir}/roles-$stamp.sql"
            counts ${oldDb} > "${dir}/counts-$stamp.original"
            say "   original: $(summary "${dir}/counts-$stamp.original")"

            say "2. restore the copy into ${scratch} and compare"
            if has_db ${scratch}; then one "DROP DATABASE ${scratch}"; fi
            one "CREATE DATABASE ${scratch}"
            runuser -u postgres -- pg_restore -h /run/postgresql --exit-on-error -d ${scratch} < "${dir}/${oldDb}-$stamp.dump"
            counts ${scratch} > "${dir}/counts-$stamp.restored"
            if ! cmp -s "${dir}/counts-$stamp.original" "${dir}/counts-$stamp.restored"; then
              diff "${dir}/counts-$stamp.original" "${dir}/counts-$stamp.restored" > "${dir}/counts-$stamp.diff" || true
              one "DROP DATABASE ${scratch}"
              refuse "the restored copy differs from ${oldDb} (see ${dir}/counts-$stamp.diff); the copy is kept"
            fi
            say "   restored copy matches: $(summary "${dir}/counts-$stamp.restored")"

            n=$(users_on ${oldDb})
            if [ "$n" != 0 ]; then
              one "DROP DATABASE ${scratch}"
              refuse "$n connection(s) to ${oldDb} appeared during the copy; the copy is kept"
            fi
            if has_db ${newDb}; then
              say "dropping the empty ${newDb} database an earlier postgresql-setup made"
              one "DROP DATABASE ${newDb}"
            fi
            say "3. rename the database ${oldDb} -> ${newDb}"
            one "ALTER DATABASE ${oldDb} RENAME TO ${newDb}"

            say "4. compare ${newDb} with the copy"
            counts ${newDb} > "${dir}/counts-$stamp.after"
            if ! cmp -s "${dir}/counts-$stamp.original" "${dir}/counts-$stamp.after"; then
              diff "${dir}/counts-$stamp.original" "${dir}/counts-$stamp.after" > "${dir}/counts-$stamp.diff" || true
              say "STOP: ${newDb} differs from the copy after the rename (see ${dir}/counts-$stamp.diff); ${scratch} is kept. The way back is in docs/guides/cassini-move.md."
              exit 1
            fi
            say "   ${newDb} matches the copy"
            say "5. drop the scratch database ${scratch}; the copy stays in ${dir}"
            one "DROP DATABASE ${scratch}"
          else
            say "database: already ${newDb}, nothing to do"
          fi

          # ---- the role ----
          if [ $move_role = yes ]; then
            if has_role ${newRole}; then
              say "dropping the empty role ${newRole} an earlier postgresql-setup made"
              one "DROP ROLE ${newRole}"
            fi
            say "rename the role ${oldRole} -> ${newRole}"
            one "ALTER ROLE ${oldRole} RENAME TO ${newRole}"
          else
            say "role: already ${newRole}, nothing to do"
          fi

          # ---- the voice folder ----
          if [ $move_voice = yes ]; then
            say "move ${oldVoice} -> ${newVoice} (same filesystem, same owner)"
            mv -T ${oldVoice} ${newVoice}
          else
            say "voice folder: already ${newVoice} or never made, nothing to do"
          fi
          say "done"
        '';
      };
    }
    // lib.genAttrs [ "cassini-hub" "cassini-voice" ] (_: {
      # Not on a half-moved system.
      requires = [ "cassini-move.service" ];
      after = [ "cassini-move.service" ];
    });
  };
}
