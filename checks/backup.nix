# The backup module (modules/infra/backup.nix) in a test VM, run by
# `nix flake check` and so by check.yml. A local folder stands in for Google
# Drive, and plain files stand in for the agenix secrets. The test runs the
# real service three times, checks what prune removed, then restores the
# snapshot and reads the files and the Postgres dump back. Last, it breaks a
# run and checks that the failure, and only the failure, reaches ntfy (a
# small stand-in server that records what it is sent).
{ pkgs }:
let
  ntfySink = pkgs.writeText "ntfy-sink.py" ''
    import http.server

    class H(http.server.BaseHTTPRequestHandler):
        def do_POST(self):
            body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
            with open("/tmp/ntfy-posts", "a") as f:
                f.write(self.path + "\n")
                f.write("title: " + str(self.headers.get("Title")) + "\n")
                f.write("auth: " + str(self.headers.get("Authorization")) + "\n")
                f.write(body.decode(errors="replace") + "\n--\n")
            self.send_response(200)
            self.end_headers()

    http.server.HTTPServer(("127.0.0.1", 2586), H).serve_forever()
  '';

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
        alertTopic = "backup-test";
      };
      systemd.services.ntfy-sink = {
        wantedBy = [ "multi-user.target" ];
        serviceConfig.ExecStart = "${pkgs.python3}/bin/python3 ${ntfySink}";
      };
      # The local backend in place of Drive; the remote keeps its name.
      services.restic.backups.desktop.rcloneConfig = lib.mkForce { type = "local"; };
      environment.systemPackages = [ pkgs.jq ];
    };

  testScript = ''
    machine.wait_for_unit("postgresql.target")
    machine.wait_for_open_port(2586)
    machine.succeed("install -d -m 0755 /run/agenix")
    machine.succeed("printf 'apps_token = tk_test\\n' > /run/agenix/ntfy-passwords")
    machine.succeed("head -c 32 /dev/urandom | base64 > /run/agenix/restic-password")
    # Same shape as the real sign-in file (a quoted JSON token); the local
    # backend ignores it, and systemd has to parse it.
    machine.succeed("""printf '%s\\n' "RCLONE_CONFIG_GDRIVE_TOKEN='{\\"refresh_token\\":\\"x\\"}'" > /run/agenix/rclone-drive""")
    machine.succeed("mkdir -p /srv/data && echo hello > /srv/data/a.txt")
    machine.succeed("sudo -u postgres psql -d testdb -c 'create table t (x int); insert into t values (424242);'")

    # First run: creates the repository, backs up, prunes, checks.
    machine.succeed("systemctl start restic-backups-desktop.service")
    machine.succeed("test \"$(restic-desktop snapshots --json | jq length)\" = 1")

    # Two more runs the same day. --keep-daily 7 keeps the newest snapshot
    # of each day, and restic also keeps the oldest while there are fewer
    # days than the policy asks for (restic docs, "Removing snapshots
    # according to a policy"). So the third run's forget --prune removes
    # the second snapshot and keeps the first and third.
    machine.succeed("systemctl start restic-backups-desktop.service")
    machine.succeed("test \"$(restic-desktop snapshots --json | jq length)\" = 2")
    second = machine.succeed("restic-desktop snapshots --json | jq -r 'sort_by(.time) | .[1].id'").strip()
    machine.succeed("echo again > /srv/data/b.txt")
    machine.succeed("systemctl start restic-backups-desktop.service")
    machine.succeed("test \"$(restic-desktop snapshots --json | jq length)\" = 2")
    machine.fail(f"restic-desktop snapshots --json | jq -e --arg id {second} 'any(.[]; .id == $id)'")

    # Restore and read back.
    machine.succeed("restic-desktop restore latest --target /tmp/r")
    machine.succeed("diff /srv/data/a.txt /tmp/r/srv/data/a.txt")
    machine.succeed("diff /srv/data/b.txt /tmp/r/srv/data/b.txt")
    machine.succeed("grep -q 'CREATE DATABASE testdb' /tmp/r/var/backup/postgresql/all.sql")
    machine.succeed("grep -q '^424242$' /tmp/r/var/backup/postgresql/all.sql")
    machine.succeed("restic-desktop check")

    # Three good runs sent nothing.
    machine.succeed("test ! -e /tmp/ntfy-posts")

    # A run with the password gone fails, and the failure is posted.
    machine.succeed("mv /run/agenix/restic-password /run/agenix/restic-password.off")
    machine.fail("systemctl start restic-backups-desktop.service")
    machine.wait_until_succeeds("grep -qx /backup-test /tmp/ntfy-posts", timeout=60)
    machine.succeed("grep -qx 'title: Desktop backup failed' /tmp/ntfy-posts")
    machine.succeed("grep -qx 'auth: Bearer tk_test' /tmp/ntfy-posts")
    print(machine.succeed("cat /tmp/ntfy-posts"))
    machine.succeed("test $(grep -cx /backup-test /tmp/ntfy-posts) = 1")
  '';
}
