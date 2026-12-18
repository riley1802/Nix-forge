# Narrow, password-free access for the agents that work on this desktop as
# rileyt (Riley's ask, Dec 18 2026), so routine work stops waiting on a
# password prompt. Nothing here gives root, and pkexec stays the way to get
# root for everything else.
#
# 1. systemd: polkit lets the user rileyt start, stop, restart and reset-failed
#    only the units in `units`, without a password. Every other unit, and every
#    other action (enable, disable, edit, daemon-reload, power), still asks.
#    Run it as plain `systemctl restart jarvis-hub.service`, not through
#    pkexec: the rule is on systemd's own check for the calling user.
#
# 2. Postgres: a login role named after the user, read-only, on the "jarvis"
#    database only (SELECT on its tables, except the sign-in tables). It signs
#    in by peer auth, so `psql -d jarvis` as rileyt works with no password and
#    no general access as the postgres superuser. A one-shot makes the role and
#    grants; a timer repeats it hourly so tables the hub adds later show up.
#
# https://www.freedesktop.org/software/polkit/docs/latest/polkit.8.html
# https://www.postgresql.org/docs/current/sql-grant.html
{
  config,
  lib,
  ...
}:
let
  cfg = config.my.infra.agent-access;
  pg = config.services.postgresql;
  user = config.my.user;
  verbs = [
    "start"
    "stop"
    "restart"
    "reset-failed"
  ];
  rule = ''
    // Written by modules/infra/agent-access.nix.
    polkit.addRule(function(action, subject) {
      var units = ${builtins.toJSON cfg.units};
      var verbs = ${builtins.toJSON verbs};
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          subject.user == ${builtins.toJSON user} &&
          verbs.indexOf(action.lookup("verb")) >= 0 &&
          units.indexOf(action.lookup("unit")) >= 0) {
        return polkit.Result.YES;
      }
    });
  '';
  quoteList = tables: lib.concatMapStringsSep ", " (t: "'${t}'") tables;
  role = ''"${user}"'';
in
{
  options.my.infra.agent-access = {
    enable = lib.mkEnableOption "password-free start/stop/restart of a fixed list of units, and a read-only Postgres role, for the user's agents";

    units = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        # Cassini and Jarvis
        "jarvis-hub.service"
        "jarvis-voice.service"
        "nemotron-speech.service"
        "minicpm-ocr.service"
        "minicpm-ocr-parse.service"
        "cassini-harrier.service"
        "cassini-reranker.service"
        "cassini-assetlinks.service"
        "cassini-index-tablespace.service"
        "cassini-mail-idle.service"
        "cassini-mail-sync.service"
        "cassini-mail-sync.timer"
        "cassini-db-readonly.service"
        "cassini-db-readonly.timer"
        # The AV1 re-encode loop and its timer (the loop is stopped for games).
        "av1-loop.service"
        "av1-loop.timer"
      ];
      description = "Units the user may start, stop, restart and reset-failed with no password. Full names, with .service or .timer. Naming a unit that does not exist is harmless.";
    };

    database = lib.mkOption {
      type = lib.types.str;
      default = "jarvis";
      description = "The one database the read-only role may read.";
    };

    hiddenTables = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "auth_pin"
        "auth_user"
        "auth_sessions"
        "auth_events"
        "passkeys"
      ];
      description = "Tables in that database the read-only role may not read: the sign-in tables (PIN hash, sessions, passkeys).";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = pg.enable;
        message = "infra/agent-access makes a Postgres role, and Postgres is not on";
      }
    ];

    security.polkit.extraConfig = rule;

    systemd = {
      services.cassini-db-readonly = {
        description = "Read-only Postgres role for ${user} on the ${cfg.database} database";
        after = [ "postgresql-setup.service" ];
        requires = [ "postgresql-setup.service" ];
        wantedBy = [ "multi-user.target" ];
        path = [ pg.package ];
        serviceConfig = {
          Type = "oneshot";
          User = "postgres";
          Group = "postgres";
        };
        script = ''
          psql() { command psql -h /run/postgresql -X -q -v ON_ERROR_STOP=1 "$@"; }
          # A login role that can do nothing by itself; peer auth ties it to the Linux user.
          if [ "$(psql -d postgres -tAc "SELECT count(*) FROM pg_roles WHERE rolname = '${user}'")" = 0 ]; then
            psql -d postgres -c 'CREATE ROLE ${role} LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS'
          fi
          psql -d postgres -c 'ALTER ROLE ${role} SET default_transaction_read_only = on'
          # SELECT on every current table of the one database, minus the sign-in tables.
          psql -d ${cfg.database} <<'SQL'
          GRANT USAGE ON SCHEMA public TO ${role};
          GRANT SELECT ON ALL TABLES IN SCHEMA public TO ${role};
          DO $$
          DECLARE t text;
          BEGIN
            FOR t IN SELECT tablename FROM pg_tables
                     WHERE schemaname = 'public' AND tablename IN (${quoteList cfg.hiddenTables})
            LOOP
              EXECUTE format('REVOKE ALL ON public.%I FROM ${role}', t);
            END LOOP;
          END
          $$;
          SQL
        '';
      };

      timers.cassini-db-readonly = {
        description = "Refresh the read-only role's grants (the hub adds tables)";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "hourly";
          Persistent = true;
          RandomizedDelaySec = "5min";
        };
      };
    };
  };
}
