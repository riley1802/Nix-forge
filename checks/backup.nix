# The backup module (modules/infra/backup.nix) in a test VM, run by
# `nix flake check` and so by check.yml. A local folder stands in for Google
# Drive, and plain files stand in for the agenix secrets. The test runs the
# real service twice, then restores the snapshot and reads the files and the
# Postgres dump back.
{ pkgs }:
let
  # The two options of agenix the module uses, without decryption.
  agenixStub =
    { lib, ... }:
    {
      options.age.secrets = lib.mkOption {
        default = { };
        type = lib.types.attrsOf (
          lib.types.submodule (
            { name, ... }:
            {
              options = {
                file = lib.mkOption { type = lib.types.path; };
                mode = lib.mkOption {
                  type = lib.types.str;
                  default = "0400";
                };
                path = lib.mkOption {
                  type = lib.types.str;
                  default = "/run/agenix/${name}";
                };
              };
            }
          )
        );
      };
    };
in
pkgs.testers.runNixOSTest {
  name = "backup";
  nodes.machine =
    { lib, ... }:
    {
      imports = [
        ../modules/core/settings.nix
        ../modules/infra/backup.nix
        agenixStub
      ];
      my.user = "riley";
      users.users.riley.isNormalUser = true;
      services.postgresql = {
        enable = true;
        ensureDatabases = [ "testdb" ];
      };
      my.infra.backup = {
        enable = true;
        repository = "rclone:gdrive:/var/lib/test-repo";
        paths = [
          "/var/backup/postgresql"
          "/srv/data"
        ];
      };
      # The local backend in place of Drive; the remote keeps its name.
      services.restic.backups.desktop.rcloneConfig = lib.mkForce { type = "local"; };
      environment.systemPackages = [ pkgs.jq ];
    };

  testScript = ''
    machine.wait_for_unit("postgresql.target")
    machine.succeed("install -d -m 0755 /run/agenix")
    machine.succeed("head -c 32 /dev/urandom | base64 > /run/agenix/restic-password")
    # Same shape as the real sign-in file (a quoted JSON token); the local
    # backend ignores it, and systemd has to parse it.
    machine.succeed("""printf '%s\\n' "RCLONE_CONFIG_GDRIVE_TOKEN='{\\"refresh_token\\":\\"x\\"}'" > /run/agenix/rclone-drive""")
    machine.succeed("mkdir -p /srv/data && echo hello > /srv/data/a.txt")
    machine.succeed("sudo -u postgres psql -d testdb -c 'create table t (x int); insert into t values (424242);'")

    # First run: creates the repository, backs up, prunes, checks.
    machine.succeed("systemctl start restic-backups-desktop.service")
    machine.succeed("test \"$(restic-desktop snapshots --json | jq length)\" = 1")

    # Second run the same day: --keep-daily 7 keeps one snapshot a day,
    # so forget --prune removes the first.
    machine.succeed("echo again > /srv/data/b.txt")
    machine.succeed("systemctl start restic-backups-desktop.service")
    machine.succeed("test \"$(restic-desktop snapshots --json | jq length)\" = 1")

    # Restore and read back.
    machine.succeed("restic-desktop restore latest --target /tmp/r")
    machine.succeed("diff /srv/data/a.txt /tmp/r/srv/data/a.txt")
    machine.succeed("diff /srv/data/b.txt /tmp/r/srv/data/b.txt")
    machine.succeed("grep -q 'CREATE DATABASE testdb' /tmp/r/var/backup/postgresql/all.sql")
    machine.succeed("grep -q '^424242$' /tmp/r/var/backup/postgresql/all.sql")
    machine.succeed("restic-desktop check")
  '';
}
