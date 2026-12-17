# Cassini mail sync: mbsync pulls IMAP into a Maildir; goimapnotify runs IDLE
# and calls the same sync script. A 15-minute timer is the backup when IDLE
# misses a message. Account names, passwords, and Maildir paths live only in
# agenix secrets (see docs/guides/cassini-mail.md). Outbound IMAP only; no
# tailnet listener and no Homepage card.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.cassini-mail;
in
{
  options.my.services.cassini-mail.enable =
    lib.mkEnableOption "Cassini mail sync (mbsync + goimapnotify)";

  config = lib.mkIf cfg.enable (
    let
      # Store path, not config.system.path: that closure includes this unit.
      sync = pkgs.writeShellScriptBin "cassini-mail-sync" ''
        exec ${pkgs.isync}/bin/mbsync -c ${config.age.secrets.cassini-mail-mbsyncrc.path} -a
      '';
    in
    {
      users.groups.cassini-mail = { };
      users.users.cassini-mail = {
        isSystemUser = true;
        group = "cassini-mail";
        home = "/var/lib/cassini-mail";
        createHome = true;
      };

      age.secrets.cassini-mail-mbsyncrc = {
        file = ../../secrets/cassini-mail-mbsyncrc.age;
        mode = "0440";
        owner = "root";
        group = "cassini-mail";
      };
      age.secrets.cassini-mail-imapnotify = {
        file = ../../secrets/cassini-mail-imapnotify.age;
        mode = "0440";
        owner = "root";
        group = "cassini-mail";
      };

      environment.systemPackages = [ sync ];

      systemd = {
        services.cassini-mail-sync = {
          description = "Pull every channel in the secret mbsync config";
          serviceConfig = {
            Type = "oneshot";
            User = "cassini-mail";
            Group = "cassini-mail";
            ExecStart = lib.getExe sync;
            WorkingDirectory = "/var/lib/cassini-mail";
            Nice = 10;
          };
        };

        timers.cassini-mail-sync = {
          description = "15-minute backup for when IDLE misses a message";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "*:0/15";
            Persistent = true;
            AccuracySec = "1min";
          };
        };

        services.cassini-mail-idle = {
          description = "IMAP IDLE via goimapnotify; triggers sync on new mail";
          wantedBy = [ "multi-user.target" ];
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          serviceConfig = {
            User = "cassini-mail";
            Group = "cassini-mail";
            Restart = "on-failure";
            RestartSec = 10;
            ExecStart = "${lib.getExe pkgs.goimapnotify} -conf ${config.age.secrets.cassini-mail-imapnotify.path} -log-level info";
            WorkingDirectory = "/var/lib/cassini-mail";
          };
        };
      };
    }
  );
}
