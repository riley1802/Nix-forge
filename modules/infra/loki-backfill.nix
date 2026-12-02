# One-time job: loads the journal's older lines into Loki under the label
# backfill="true". Riley asked for it on Dec 2 after Loki refused Nov 26 to
# Dec 1 on first start (Loki only takes a line up to an hour older than the
# newest line of the same stream). Runs once per machine: it leaves a
# `done` file and never starts again. Remove this module after it has run.
# Loki refuses lines older than one week (reject_old_samples_max_age), so
# it has to run before Dec 3 23:07 UTC to get the oldest day.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.infra.loki-backfill;
  server = config.services.loki.configuration.server;
  script = pkgs.writers.writePython3 "loki-backfill" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./loki-backfill.py);
in
{
  options.my.infra.loki-backfill.enable =
    lib.mkEnableOption "the one-time load of the journal's older days into Loki";

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.infra.loki.enable;
        message = "infra/loki-backfill loads logs into Loki; enable infra/loki too";
      }
    ];

    systemd.services.loki-backfill = {
      description = "One-time load of the journal's older days into Loki";
      after = [ "loki.service" ];
      requires = [ "loki.service" ];
      wantedBy = [ "multi-user.target" ];
      unitConfig.ConditionPathExists = "!/var/lib/loki-backfill/done";
      environment = {
        LOKI_URL = "http://${server.http_listen_address}:${toString server.http_listen_port}";
        # 2026-12-02 08:00 UTC: Fluent Bit sends everything after this.
        BACKFILL_END = "1796198400";
        # Below Loki's 4 MB/s ingestion limit.
        BACKFILL_BYTES_PER_SECOND = "1500000";
        JOURNALCTL = "${config.systemd.package}/bin/journalctl";
      };
      serviceConfig = {
        # exec, not oneshot: a deploy doesn't wait for the load to finish.
        Type = "exec";
        DynamicUser = true;
        SupplementaryGroups = "systemd-journal";
        StateDirectory = "loki-backfill";
        ExecStart = "${script}";
        # Mark it done only after a clean exit.
        ExecStopPost = pkgs.writeShellScript "loki-backfill-done" ''
          if [ "$SERVICE_RESULT" = success ]; then
            ${pkgs.coreutils}/bin/touch "$STATE_DIRECTORY/done"
          fi
        '';
      };
    };
  };
}
