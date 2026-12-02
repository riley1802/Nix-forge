# Fluent Bit: reads the systemd journal and sends each line to Loki. The
# journal already holds every service's log, Podman containers included
# (oci-containers log to journald). Riley's pick, Dec 2, over Alloy and Vector:
# light, and set up in Nix like the rest of Nix-forge.
# https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/services/monitoring/fluent-bit.nix
# https://docs.fluentbit.io/manual/data-pipeline/inputs/systemd
# https://docs.fluentbit.io/manual/data-pipeline/outputs/loki
{ config, lib, ... }:
let
  cfg = config.my.infra.fluent-bit;
  loki = config.services.loki.configuration.server;
  # Fields kept from each journal entry, after strip_underscores and lowercase
  # turn _SYSTEMD_UNIT into systemd_unit and so on.
  labelFields = [
    "systemd_unit"
    "syslog_identifier"
    "priority"
  ];
in
{
  options.my.infra.fluent-bit.enable =
    lib.mkEnableOption "Fluent Bit, which sends the journal to Loki";

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.infra.loki.enable;
        message = "infra/fluent-bit sends logs to Loki; enable infra/loki too";
      }
    ];

    services.fluent-bit = {
      enable = true;
      settings = {
        service = {
          flush = 5;
          log_level = "warn";
        };
        pipeline = {
          inputs = [
            {
              name = "systemd";
              tag = "journal";
              # Where it left off, so a restart neither skips nor repeats.
              # On the very first start it reads the whole journal (about 5
              # days at the 500 MB cap).
              db = "/var/lib/fluent-bit/journal.db";
              strip_underscores = "on";
              lowercase = "on";
            }
          ];
          filters = [
            {
              # Keep the log line and the fields that become labels.
              name = "record_modifier";
              match = "journal";
              allowlist_key = [ "message" ] ++ labelFields;
            }
          ];
          outputs = [
            {
              name = "loki";
              match = "journal";
              host = loki.http_listen_address;
              port = loki.http_listen_port;
              labels = "job=journal, host=desktop, unit=$systemd_unit, identifier=$syslog_identifier, priority=$priority";
              remove_keys = lib.concatStringsSep ", " labelFields;
              # Only `message` is left, so the line is the plain log text.
              drop_single_key = "raw";
              line_format = "json";
            }
          ];
        };
      };
    };

    # The module runs it as a DynamicUser with no state directory; the cursor
    # database needs one.
    systemd.services.fluent-bit = {
      after = [ "loki.service" ];
      wants = [ "loki.service" ];
      serviceConfig.StateDirectory = "fluent-bit";
    };
  };
}
