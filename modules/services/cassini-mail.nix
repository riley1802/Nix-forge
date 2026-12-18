# Cassini mail sync: mbsync pulls IMAP into a Maildir under /data/mail;
# goimapnotify runs IDLE and calls the same sync script. A 15-minute timer is
# the backup when IDLE misses a message. Outlook signs in with OAuth2: oama
# (nixpkgs) fetches the access token, mbsync uses it through the Cyrus SASL
# XOAUTH2 plugin. Account names, passwords and the oama app id live only in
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
  stateDir = "/var/lib/cassini-mail";
  mailDir = "/data/mail";
  # isync with the Cyrus SASL XOAUTH2 plugin, for Outlook's OAuth2-only IMAP.
  isync = pkgs.isync.override { withCyrusSaslXoauth2 = true; };
  # What `oama access <address>` (the PassCmd / passwordCMD in the secrets) needs:
  # its config symlink, a token store, and gpg to encrypt the tokens.
  oamaEnv = {
    XDG_CONFIG_HOME = "${stateDir}/config";
    XDG_STATE_HOME = "${stateDir}/state";
    GNUPGHOME = "${stateDir}/gnupg";
  };
  oamaPath = lib.makeBinPath [
    pkgs.oama
    pkgs.gnupg
  ];
in
{
  options.my.services.cassini-mail.enable =
    lib.mkEnableOption "Cassini mail sync (mbsync + goimapnotify)";

  config = lib.mkIf cfg.enable (
    let
      # Store path, not config.system.path: that closure includes this unit.
      sync = pkgs.writeShellScriptBin "cassini-mail-sync" ''
        export PATH=${oamaPath}:$PATH
        ${lib.concatLines (lib.mapAttrsToList (k: v: "export ${k}=${v}") oamaEnv)}
        exec ${isync}/bin/mbsync -c ${config.age.secrets.cassini-mail-mbsyncrc.path} -a
      '';
    in
    {
      users.groups.cassini-mail = { };
      users.users.cassini-mail = {
        isSystemUser = true;
        group = "cassini-mail";
        home = stateDir;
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
      # oama's config.yaml: the Microsoft app's client id (and tenant, if not common).
      age.secrets.cassini-mail-oama = {
        file = ../../secrets/cassini-mail-oama.age;
        mode = "0440";
        owner = "root";
        group = "cassini-mail";
      };

      environment.systemPackages = [ sync ];

      systemd = {
        tmpfiles.settings.cassini-mail = {
          "${mailDir}".d = {
            mode = "0750";
            user = "cassini-mail";
            group = "cassini-mail";
          };
          "${stateDir}/config".d = {
            mode = "0750";
            user = "cassini-mail";
            group = "cassini-mail";
          };
          "${stateDir}/config/oama".d = {
            mode = "0750";
            user = "cassini-mail";
            group = "cassini-mail";
          };
          "${stateDir}/state".d = {
            mode = "0700";
            user = "cassini-mail";
            group = "cassini-mail";
          };
          "${stateDir}/gnupg".d = {
            mode = "0700";
            user = "cassini-mail";
            group = "cassini-mail";
          };
          "${stateDir}/config/oama/config.yaml"."L+".argument = config.age.secrets.cassini-mail-oama.path;
        };

        services.cassini-mail-sync = {
          description = "Pull every channel in the secret mbsync config";
          unitConfig.RequiresMountsFor = [ mailDir ];
          serviceConfig = {
            Type = "oneshot";
            User = "cassini-mail";
            Group = "cassini-mail";
            ExecStart = lib.getExe sync;
            WorkingDirectory = stateDir;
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
          unitConfig.RequiresMountsFor = [ mailDir ];
          path = [
            pkgs.oama
            pkgs.gnupg
          ];
          environment = oamaEnv;
          serviceConfig = {
            User = "cassini-mail";
            Group = "cassini-mail";
            Restart = "on-failure";
            RestartSec = 10;
            ExecStart = "${lib.getExe pkgs.goimapnotify} -conf ${config.age.secrets.cassini-mail-imapnotify.path} -log-level info";
            WorkingDirectory = stateDir;
          };
        };
      };
    }
  );
}
