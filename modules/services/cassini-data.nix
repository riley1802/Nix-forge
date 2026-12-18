# Cassini's home on the Samsung NVMe, /data: everything of Cassini's that is
# not a default Linux or Postgres location lives here.
#
#   /data/knowledge       the knowledge-base folder (documents Cassini reads)
#   /data/postgres-index  a Postgres tablespace, "cassini_index", for the
#                         search-index (Harrier embedding) tables
#   /data/cache           caches that can be rebuilt
#   /data/mail            the Maildir (made by services/cassini-mail)
#
# Core records (the hub's chat, history, schedule, health) stay in the shared
# Postgres on the root disk, in the default tablespace. Only tables created
# with TABLESPACE cassini_index land on /data. Nothing here is created for
# the tables themselves: the hub makes them when the search index is built.
#
# The backup (infra/backup) copies /data but leaves out mail, the index
# tablespace and cache; see modules/infra/backup.nix.
{
  config,
  lib,
  ...
}:
let
  cfg = config.my.services.cassini-data;
  pg = config.services.postgresql;
  user = config.my.user;
  tablespace = "cassini_index";
  indexDir = "/data/postgres-index";
  # Members of cassini-data can read and write the knowledge and cache folders.
  groupMembers = [
    user
  ]
  ++ lib.optional config.my.services.jarvis-hub.enable "jarvis"
  ++ lib.optional config.my.services.cassini-knowledge.enable "cassini-knowledge";
in
{
  options.my.services.cassini-data = {
    enable = lib.mkEnableOption "Cassini's /data layout (knowledge folder, search-index tablespace, cache)";
    indexRoles = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "jarvis" ];
      description = "Postgres roles allowed to create tables in the cassini_index tablespace (when the role exists).";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = pg.enable;
        message = "services/cassini-data puts a tablespace in Postgres, which is not on";
      }
    ];

    users.groups.cassini-data.members = groupMembers;

    systemd = {
      tmpfiles.settings.cassini-data = {
        "/data/knowledge".d = {
          mode = "2770";
          inherit user;
          group = "cassini-data";
        };
        "/data/cache".d = {
          mode = "2770";
          inherit user;
          group = "cassini-data";
        };
        "${indexDir}".d = {
          mode = "0700";
          user = "postgres";
          group = "postgres";
        };
      };

      # postgresql.service runs with ProtectSystem=strict, so the server cannot
      # write to the tablespace folder (CREATE TABLESPACE failed with "could not
      # set permissions ... Read-only file system"). The leading "-" skips the
      # path when /data is not mounted, so Postgres still starts without it.
      services.postgresql.serviceConfig.ReadWritePaths = [ "-${indexDir}" ];

      # Makes the tablespace once, after the databases and roles exist.
      # CREATE TABLESPACE cannot run inside a transaction, so it is two checks
      # and a plain psql -c. It does not restart Postgres.
      services.cassini-index-tablespace = {
        description = "Create the cassini_index Postgres tablespace on /data";
        after = [ "postgresql-setup.service" ];
        requires = [ "postgresql-setup.service" ];
        wantedBy = [ "multi-user.target" ];
        unitConfig.RequiresMountsFor = [ "/data" ];
        path = [ pg.package ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          User = "postgres";
          Group = "postgres";
        };
        script = ''
          psql() { command psql -h /run/postgresql -X -v ON_ERROR_STOP=1 -d postgres "$@"; }
          if [ "$(psql -tAc "SELECT count(*) FROM pg_tablespace WHERE spcname = '${tablespace}'")" = 0 ]; then
            psql -c "CREATE TABLESPACE ${tablespace} LOCATION '${indexDir}'"
          fi
          ${lib.concatMapStringsSep "\n" (role: ''
            if [ "$(psql -tAc "SELECT count(*) FROM pg_roles WHERE rolname = '${role}'")" = 1 ]; then
              psql -c 'GRANT CREATE ON TABLESPACE ${tablespace} TO "${role}"'
            fi
          '') cfg.indexRoles}
        '';
      };
    };
  };
}
