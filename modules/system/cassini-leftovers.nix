# What Cassini left in Postgres, until the wipe. Temporary.
#
# Cassini was taken off this desktop on Riley's ask (Dec 22 2026). Its
# database "cassini" and its tablespace "cassini_index" are still in the
# shared Postgres that Immich and FreshRSS use. postgresql.service runs with
# ProtectSystem=strict, so the server needs this path to keep writing to the
# tablespace, and to drop it. The leading "-" lets Postgres start when /data
# is not mounted.
#
# Everything that is left, and how it goes: docs/guides/cassini-removed.md.
{ config, lib, ... }:
let
  cfg = config.my.system.cassini-leftovers;
in
{
  options.my.system.cassini-leftovers.enable =
    lib.mkEnableOption "write access for Postgres to the tablespace Cassini left on /data";

  config = lib.mkIf cfg.enable {
    systemd.services.postgresql.serviceConfig.ReadWritePaths = [ "-/data/postgres-index" ];
  };
}
