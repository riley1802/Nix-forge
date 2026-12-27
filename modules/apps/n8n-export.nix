# Nightly copy of every n8n workflow as JSON, the safety net for edits that
# break a workflow. Riley's pick, Dec 8 2026: kept 30 nights.
#
# Why: n8n keeps old workflow versions, but without a paid licence it prunes
# them after 24 hours (DEFAULT_WORKFLOW_HISTORY_PRUNE_LIMIT in n8n 2.34.6).
# A bad edit noticed two days later could not be rolled back from n8n alone.
#
# What it runs: n8n's own `n8n export:workflow --backup` (= --all --pretty
# --separate), one file per workflow named <workflow id>.json. Saved
# credentials (passwords, keys) are not in it; workflows only point to them.
# https://docs.n8n.io/hosting/cli-commands/#export-workflows-and-credentials
#
# How: the unit runs as the same dynamic user as n8n.service (User=n8n with
# DynamicUser, same StateDirectory), with n8n's own environment, so the CLI
# opens the same database. Each run writes into a temporary folder and
# renames it to the run's time only when the export worked, so a folder
# that exists is complete. Folders older than keepDays are deleted; the
# newest folder is never deleted.
#
# It waits until n8n itself says it is ready. After an n8n update both of them
# upgrade the database at their start, and with SQLite nothing keeps them
# apart: on Dec 27 2026 the export hung on a half-done upgrade and kept the
# database locked, and n8n restarted 146 times until the export was killed.
# "Ready" (/healthz/readiness) means connected and upgraded
# (packages/cli/src/abstract-server.ts in n8n 2.39.6).
#
# When: daily at `time`, and once at each boot and at the deploy that adds
# this unit. Persistent, so a night the desktop was off runs at next boot.
# A failed run posts to ntfy (alertTopic); a good night sends nothing.
#
# Read or restore: `n8n-export-copy` lists the nights; `n8n-export-copy NIGHT`
# copies that night into ~/n8n-restore/NIGHT (asks for your password). Import
# a file in n8n's editor (docs/guides/n8n-export.md).
#
# Remove: my.apps.n8n-export.enable = false. The folder
# /var/lib/private/n8n-export stays until deleted by hand.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.apps.n8n-export;
  n8nUnit = config.systemd.services.n8n;
  stateDir = "/var/lib/n8n-export"; # DynamicUser: really /var/lib/private/n8n-export
  rootDir = "/var/lib/private/n8n-export"; # what root sees, for n8n-export-copy
  readyUrl = "http://127.0.0.1:${toString config.services.n8n.environment.N8N_PORT}/healthz/readiness";

  exportScript = pkgs.writeShellApplication {
    name = "n8n-export-run";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.findutils
      pkgs.gnugrep
    ];
    text = ''
      # Up to 5 minutes; normally a few seconds after a start, none at night.
      deadline=$((SECONDS + 300))
      until curl --silent --fail --max-time 5 --output /dev/null ${readyUrl}; do
        if [ "$SECONDS" -ge "$deadline" ]; then
          echo "n8n-export: n8n was not ready within 5 minutes; nothing was exported." >&2
          exit 1
        fi
        sleep 2
      done

      night="$(date +%Y-%m-%d_%H%M)"
      tmp="${stateDir}/.partial-$night"
      rm -rf "$tmp"
      mkdir -p "$tmp"

      if ! out="$(${lib.getExe config.services.n8n.package} export:workflow --backup --output="$tmp/" 2>&1)"; then
        if grep -q "No workflows found" <<<"$out"; then
          echo "n8n-export: n8n has no workflows yet; nothing to save."
          rm -rf "$tmp"
          exit 0
        fi
        echo "$out" | tail -n 20
        rm -rf "$tmp"
        exit 1
      fi
      echo "$out" | tail -n 3

      count="$(find "$tmp" -maxdepth 1 -name '*.json' | wc -l)"
      mv "$tmp" "${stateDir}/$night"
      echo "n8n-export: saved $count workflows in ${stateDir}/$night"

      # Keep keepDays of nights. Never delete the newest folder.
      newest="$(find "${stateDir}" -mindepth 1 -maxdepth 1 -type d ! -name '.partial-*' -printf '%f\n' | sort | tail -n 1)"
      find "${stateDir}" -mindepth 1 -maxdepth 1 -type d ! -name "$newest" \
        -mtime +${toString (cfg.keepDays - 1)} -print -exec rm -rf {} +
    '';
  };

  # Lists the nights, or copies one night into ~/n8n-restore/NIGHT owned by
  # you. The export folder is root-only (DynamicUser), so this asks for your
  # password through pkexec, which sets PKEXEC_UID to the calling user.
  copyAsRoot = pkgs.writeShellApplication {
    name = "n8n-export-copy-root";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.getent
    ];
    text = ''
      if [[ $# -eq 0 ]]; then
        ls -1 "${rootDir}"
        exit 0
      fi
      night="$1"
      if [[ ! "$night" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{4}$ ]] || [[ ! -d "${rootDir}/$night" ]]; then
        echo "No night called '$night'. Run n8n-export-copy with no name to list them." >&2
        exit 1
      fi
      uid="''${PKEXEC_UID:?run this through n8n-export-copy}"
      home="$(getent passwd "$uid" | cut -d: -f6)"
      gid="$(getent passwd "$uid" | cut -d: -f4)"
      dest="$home/n8n-restore/$night"
      mkdir -p "$dest"
      cp -r "${rootDir}/$night/." "$dest/"
      chown -R "$uid:$gid" "$home/n8n-restore"
      echo "Copied to $dest"
    '';
  };

  copyCmd = pkgs.writeShellScriptBin "n8n-export-copy" ''
    # n8n-export-copy          list the saved nights
    # n8n-export-copy NIGHT    copy that night into ~/n8n-restore/NIGHT
    exec /run/wrappers/bin/pkexec ${lib.getExe copyAsRoot} "$@"
  '';

  # Posts the last lines of a failed run to ntfy, as the "apps" user.
  alertScript = pkgs.writeShellApplication {
    name = "n8n-export-alert";
    runtimeInputs = [
      pkgs.curl
      pkgs.gnused
      pkgs.coreutils
      config.systemd.package
    ];
    text = ''
      token="$(sed -nE 's/^apps_token[[:space:]]*[=:][[:space:]]*//p' ${cfg.ntfyTokenFile} | head -n 1 | tr -d '\r\n')"
      if [[ -z "$token" ]]; then
        echo "n8n-export-alert: no apps_token in ${cfg.ntfyTokenFile}" >&2
        exit 1
      fi
      unit=n8n-export.service
      run="$(systemctl show -p InvocationID --value "$unit")"
      log="$(journalctl --no-pager -o cat -n 8 "_SYSTEMD_INVOCATION_ID=$run" | tail -c 1500)"
      curl --fail --silent --show-error --max-time 15 --retry 3 \
        -H @<(printf 'Authorization: Bearer %s\n' "$token") \
        -H "Title: n8n workflow export failed" \
        -H "Priority: high" \
        -H "Tags: warning" \
        --data-binary "''${log:-no log lines; see journalctl -u $unit}" \
        "${cfg.ntfyUrl}/${cfg.alertTopic}" > /dev/null
    '';
  };
in
{
  options.my.apps.n8n-export = {
    enable = lib.mkEnableOption "the nightly n8n workflow export (JSON, one file per workflow)";
    keepDays = lib.mkOption {
      type = lib.types.ints.positive;
      default = 30;
      description = "Nights of exports to keep. Older folders are deleted; the newest is always kept.";
    };
    time = lib.mkOption {
      type = lib.types.str;
      default = "04:00";
      description = "Time of the nightly run (systemd OnCalendar time, local time).";
    };
    alertTopic = lib.mkOption {
      type = lib.types.str;
      default = "backup";
      description = "ntfy topic a failed run posts to. Nothing is sent when a run succeeds.";
    };
    ntfyUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://127.0.0.1:2586";
      description = "The ntfy server, on this machine.";
    };
    ntfyTokenFile = lib.mkOption {
      type = lib.types.str;
      default = "/run/agenix/ntfy-passwords";
      description = "File with the apps user's line `apps_token = ...` (modules/apps/ntfy.nix).";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.apps.n8n.enable;
        message = "apps/n8n-export needs apps/n8n (nixctl enable apps/n8n)";
      }
    ];

    environment.systemPackages = [ copyCmd ];

    # A failed run tells the phone itself, on its own topic.
    my.monitoring.whats-running.alerts.ignore = [ "n8n-export.service" ];

    systemd = {
      services.n8n-export = {
        description = "Export every n8n workflow to JSON";
        after = [ "n8n.service" ];
        # Runs once when it first appears in a deploy and at each boot.
        wantedBy = [ "multi-user.target" ];
        inherit (n8nUnit) environment;
        unitConfig.OnFailure = [ "n8n-export-alert.service" ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe exportScript;
          # Same dynamic user and data folder as n8n.service, so the CLI
          # reads n8n's own database and encryption key.
          DynamicUser = true;
          User = "n8n";
          StateDirectory = [
            "n8n"
            "n8n-export"
          ];
          # n8n.service loads any *_FILE secret this way; copy that list too.
          LoadCredential = n8nUnit.serviceConfig.LoadCredential or [ ];
          Nice = 10;
          # 5 minutes for n8n, the rest for the export (about 6 seconds with
          # 42 workflows). Under 10, so a stuck run can't outlast the deploy
          # watchdog.
          TimeoutStartSec = "9min";
          NoNewPrivileges = true;
          PrivateTmp = true;
          PrivateDevices = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          ProtectControlGroups = true;
          ProtectKernelModules = true;
          ProtectKernelTunables = true;
          # Same as n8n.service; the CLI starts the same Node runtime.
          RestrictAddressFamilies = "AF_UNIX AF_INET AF_INET6 AF_NETLINK";
          RestrictNamespaces = true;
          RestrictRealtime = true;
          RestrictSUIDSGID = true;
          LockPersonality = true;
        };
      };

      timers.n8n-export = {
        description = "Nightly n8n workflow export";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "*-*-* ${cfg.time}:00";
          Persistent = true;
        };
      };

      services.n8n-export-alert = {
        description = "Post a failed n8n workflow export to ntfy";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe alertScript;
        };
      };
    };
  };
}
