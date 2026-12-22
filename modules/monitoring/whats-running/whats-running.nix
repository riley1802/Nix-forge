# What's running: a read-only page of every service, container and listening
# program, who started it, and which file it comes from. Port 8098, loopback
# only; Tailscale Serve is the way in. It shows no command lines or secrets.
# Three units: a root collector writes a JSON file, a server with no rights
# hands that file and the page to the browser, and an alerter with no rights
# tells the phone (ntfy topic "uptime") when something is down.
# Guide: docs/guides/whats-running.md
{
  config,
  lib,
  options,
  pkgs,
  ...
}:
let
  cfg = config.my.monitoring.whats-running;
  hp = config.my.monitoring.homepage.link;
  port = 8098;

  # This repo's copy in the store: a setting is ours if its file is inside.
  root = toString ../../.. + "/";
  ours = d: lib.hasPrefix root (toString d.file);
  rel = file: lib.removePrefix root (toString file);
  switchedOff = v: (v._type or "") == "if" && !v.condition;
  defined =
    definitions: unitName:
    lib.concatMap (
      d:
      map (name: {
        unit = unitName name;
        file = toString d.file;
      }) (lib.attrNames (lib.filterAttrs (_: v: !(switchedOff v)) d.value))
    ) definitions;
  service = name: "${name}.service";
  backend = config.virtualisation.oci-containers.backend;
  units =
    defined options.systemd.services.definitionsWithLocations service
    ++ defined options.systemd.user.services.definitionsWithLocations service
    ++ defined options.virtualisation.oci-containers.containers.definitionsWithLocations (
      name: "${backend}-${name}.service"
    );

  # services.<name>.enable = true in one of our files. This is what names the
  # file for units that NixOS itself defines (Jellyfin, Immich, ...).
  turnedOnIn =
    name:
    let
      attempt = builtins.tryEval (
        let
          option = options.services.${name};
          files =
            if option ? enable && option.enable ? definitionsWithLocations then
              map (d: rel d.file) (
                lib.filter (d: ours d && d.value == true) option.enable.definitionsWithLocations
              )
            else
              [ ];
        in
        builtins.deepSeq files files
      );
    in
    if attempt.success then attempt.value else [ ];
  sources = lib.filterAttrs (_: file: file != null) (
    lib.genAttrs (lib.attrNames options.services) (
      name:
      let
        files = turnedOnIn name;
        modules = lib.filter (lib.hasPrefix "modules/") files;
      in
      if files == [ ] then null else lib.head (modules ++ files)
    )
  );
  hasSource =
    base:
    lib.any (k: base == k || lib.hasPrefix "${k}-" base || base == "${k}d") (lib.attrNames sources);

  # A file of ours that sets the unit itself. A file that only adjusts a
  # service turned on elsewhere loses to that other file.
  direct = lib.filterAttrs (_: file: file != null) (
    lib.mapAttrs (
      unit: defs:
      let
        base = lib.removeSuffix ".service" unit;
        files = map (d: rel d.file) defs;
        named = lib.filter (f: lib.hasInfix (lib.removeSuffix ".nix" (baseNameOf f)) base) files;
      in
      if named != [ ] then
        lib.head named
      else if hasSource base then
        null
      else
        lib.head files
    ) (lib.groupBy (d: d.unit) (lib.filter ours units))
  );

  fromNixos = lib.listToAttrs (
    map (d: {
      name = d.unit;
      value = "NixOS: ${lib.last (lib.splitString "/nixos/modules/" d.file)}";
    }) (lib.filter (d: lib.hasInfix "/nixos/modules/" d.file) units)
  );

  # Long-running services of ours. If one of these is stopped, say so.
  expected = map service (
    lib.filter (
      name:
      let
        unit = config.systemd.services.${name};
      in
      unit.enable
      && unit.wantedBy != [ ]
      && unit.startAt == [ ]
      && (unit.serviceConfig.Type or "simple") != "oneshot"
      && (unit.serviceConfig.Restart or "no") != "no"
      && (direct ? ${service name} || hasSource name)
    ) (lib.attrNames config.systemd.services)
  );

  meta = pkgs.writeText "whats-running-meta.json" (
    builtins.toJSON {
      drift = true;
      label = "Desktop";
      inherit
        sources
        direct
        expected
        ;
      inherit (cfg) others;
      alerts = if cfg.alerts.enable then "/run/whats-running-alert/checks.json" else null;
      nixos = fromNixos;
      compose = { };
      spawned = [ ];
    }
  );
  run = "${pkgs.python3}/bin/python3 ${./whats_running.py}";

  # Addresses the alerter asks once a minute. Each module adds its own.
  checks = pkgs.writeText "whats-running-checks.json" (
    builtins.toJSON (
      lib.mapAttrsToList (name: c: {
        inherit name;
        inherit (c) unit url;
      }) cfg.checks
    )
  );
  # The token file also holds the phone's password. As root, before the
  # alerter starts, copy only the apps_token line into its own folder,
  # readable by its user alone. No line, no start.
  tokenCopy = pkgs.writeShellScript "whats-running-alert-token" ''
    set -eu
    dir=/run/whats-running-alert
    line=$(${pkgs.gnugrep}/bin/grep -m1 -E '^apps_token[[:space:]]*[=:]' ${cfg.alerts.tokenFile}) || {
      echo "no apps_token line in ${cfg.alerts.tokenFile}" >&2
      exit 1
    }
    umask 077
    printf '%s\n' "$line" > "$dir/ntfy-token.new"
    ${pkgs.coreutils}/bin/chown --reference="$dir" "$dir/ntfy-token.new"
    ${pkgs.coreutils}/bin/chmod 0400 "$dir/ntfy-token.new"
    ${pkgs.coreutils}/bin/mv -f "$dir/ntfy-token.new" "$dir/ntfy-token"
  '';
  # The alerter may only talk to this computer and to the addresses it checks.
  hostOf = url: lib.head (builtins.match "http://([0-9.]+)([:/].*)?" url);
  # A container's 127.0.0.1 port is rewritten by Podman to the container's own
  # address before the address filter sees it, so Podman's network has to be
  # allowed too, or every container check times out (Crawl4AI, Dec 21 2026).
  # Podman's default network is 10.88.0.0/16 unless its settings name another.
  # https://github.com/containers/common/blob/main/docs/containers.conf.5.md
  podmanSubnets =
    let
      net = config.virtualisation.podman.defaultNetwork.settings;
    in
    if net ? subnets then map (s: s.subnet) net.subnets else [ "10.88.0.0/16" ];
  reachable =
    lib.unique (lib.mapAttrsToList (_: c: hostOf c.url) cfg.checks)
    ++ lib.optionals config.virtualisation.podman.enable podmanSubnets;
in
{
  options.my.monitoring.whats-running = {
    enable = lib.mkEnableOption "the What's running status page";
    others = lib.mkOption {
      type = lib.types.listOf (lib.types.attrsOf lib.types.str);
      default = [
        {
          name = "Minty";
          url = "https://rileys-minty.taile9f484.ts.net:${toString port}/";
        }
      ];
      description = "Status pages on other computers, linked at the top of this one.";
    };
    checks = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            url = lib.mkOption {
              type = lib.types.strMatching "http://[0-9.]+([:/].*)?";
              description = "Plain HTTP address, by IP, that answers without an error while the service works.";
            };
            unit = lib.mkOption {
              type = lib.types.str;
              default = "";
              description = "The systemd unit behind the address, so one outage is told once. Empty for things on other computers.";
            };
          };
        }
      );
      default = { };
      description = "Addresses the phone alerts watch, by the name the phone shows. Each module adds its own.";
    };
    alerts = {
      enable = lib.mkEnableOption "phone alerts through ntfy when something is down";
      topic = lib.mkOption {
        type = lib.types.str;
        default = "uptime";
        description = "The ntfy topic. The apps user must be allowed to publish to it.";
      };
      tokenFile = lib.mkOption {
        type = lib.types.str;
        default = "/run/agenix/ntfy-passwords";
        description = "Root-only file with the apps user's line `apps_token = ...` (apps/ntfy). Only that line is copied for the alerter.";
      };
      interval = lib.mkOption {
        type = lib.types.ints.positive;
        default = 60;
        description = "Seconds between looks.";
      };
      after = lib.mkOption {
        type = lib.types.ints.positive;
        default = 3;
        description = "Looks in a row that must fail before the phone is told, so a deploy or a restart stays quiet.";
      };
      bootGrace = lib.mkOption {
        type = lib.types.ints.unsigned;
        default = 300;
        description = "Seconds after a boot in which nothing counts as down.";
      };
      ignore = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Units whose crash is not told here, because they tell the phone themselves.";
      };
    };
  };

  config = lib.mkMerge [
    {
      # What's running: tailnet only, no sign-in, read-only. Declared even when off, so network/tailscale turns the
      # route off (tailscaled keeps a route until it is turned off).
      my.network.tailscale.routes = lib.mkOrder 630 [
        {
          port = 8098;
          on = cfg.enable;
        }
      ];
    }
    (lib.mkIf cfg.enable {
      # Homepage card (monitoring/homepage); the number keeps its place on the page.
      my.monitoring.homepage.cards.Infra = lib.mkOrder 510 [
        (hp.card "What's running" {
          icon = hp.icon "format-list-checks";
          href = hp.serve 8098;
          description = "Services, programs and who started them";
          siteMonitor = hp.local 8098 "/state.json";
        })
      ];

      assertions = [
        {
          assertion = cfg.alerts.enable -> config.services.ntfy-sh.enable;
          message = "monitoring/whats-running sends its phone alerts through ntfy; enable apps/ntfy too";
        }
      ];

      # In /etc, not in ExecStart: the list reads every unit's settings,
      # including this one's, and would otherwise depend on itself.
      environment.etc."whats-running.json".source = meta;

      systemd.services = {
        whats-running-collect = {
          description = "What's running: reads this computer's services and programs";
          wantedBy = [ "multi-user.target" ];
          restartTriggers = [ meta ];
          path = [
            config.systemd.package
          ]
          ++ lib.optional config.virtualisation.podman.enable config.virtualisation.podman.package;
          serviceConfig = {
            ExecStart = "${run} collect --meta /etc/whats-running.json --out /run/whats-running/state.json";
            RuntimeDirectory = "whats-running";
            RuntimeDirectoryMode = "0755";
            Restart = "on-failure";
            RestartSec = "5s";
            # Root, to see every process and Podman; nothing else it needs.
            NoNewPrivileges = true;
            ProtectSystem = "full";
            ProtectHome = "read-only";
            ProtectControlGroups = true;
            ProtectKernelModules = true;
            ProtectKernelTunables = true;
            IPAddressDeny = "any";
          };
        };

        whats-running = {
          description = "What's running: the status page";
          wantedBy = [ "multi-user.target" ];
          after = [ "whats-running-collect.service" ];
          wants = [ "whats-running-collect.service" ];
          serviceConfig = {
            ExecStart = "${run} serve --state /run/whats-running/state.json --page ${./page.html} --port ${toString port}";
            Restart = "on-failure";
            RestartSec = "5s";
            DynamicUser = true;
            CapabilityBoundingSet = "";
            NoNewPrivileges = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            ProtectProc = "invisible";
            PrivateDevices = true;
            PrivateTmp = true;
            RestrictAddressFamilies = [
              "AF_INET"
              "AF_UNIX"
            ];
            IPAddressAllow = "localhost";
            IPAddressDeny = "any";
          };
        };

        whats-running-alert = lib.mkIf cfg.alerts.enable {
          description = "What's running: tells the phone when something is down";
          wantedBy = [ "multi-user.target" ];
          after = [
            "whats-running-collect.service"
            "ntfy-sh.service"
          ];
          wants = [ "whats-running-collect.service" ];
          serviceConfig = {
            ExecStart = lib.concatStringsSep " " (
              [
                "${run} alert"
                "--state /run/whats-running/state.json"
                "--checks ${checks}"
                "--out /run/whats-running-alert/checks.json"
                "--memory /var/lib/whats-running-alert/told.json"
                "--ntfy http://127.0.0.1:2586"
                "--topic ${cfg.alerts.topic}"
                "--token-file /run/whats-running-alert/ntfy-token"
                "--click https://${config.my.tailnetHost}:${toString port}/"
                "--interval ${toString cfg.alerts.interval}"
                "--after ${toString cfg.alerts.after}"
                "--boot-grace ${toString cfg.alerts.bootGrace}"
              ]
              ++ map (unit: "--ignore ${unit}") cfg.alerts.ignore
            );
            # "+": runs as root, outside the sandbox, only to copy the token line.
            ExecStartPre = "+${tokenCopy}";
            Restart = "always";
            RestartSec = "10s";
            DynamicUser = true;
            # What was already told, so a restart or a reboot doesn't repeat it.
            StateDirectory = "whats-running-alert";
            RuntimeDirectory = "whats-running-alert";
            RuntimeDirectoryMode = "0755";
            CapabilityBoundingSet = "";
            NoNewPrivileges = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            ProtectProc = "invisible";
            PrivateDevices = true;
            PrivateTmp = true;
            RestrictAddressFamilies = [
              "AF_INET"
              "AF_UNIX"
            ];
            IPAddressDeny = "any";
            IPAddressAllow = reachable ++ [ "localhost" ];
          };
        };

      };

      # Listens on 127.0.0.1; Tailscale Serve proxies HTTPS from the tailnet.
      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
        port # What's running
      ];
    })
  ];
}
