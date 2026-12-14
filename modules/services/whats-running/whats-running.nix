# What's running: a read-only page of every service, container and listening
# program, who started it, and which file it comes from. Port 8098, loopback
# only; Tailscale Serve is the way in. It shows no command lines or secrets.
# Two units: a root collector writes a JSON file, and a server with no rights
# hands that file and the page to the browser.
# Guide: docs/guides/whats-running.md
{
  config,
  lib,
  options,
  pkgs,
  ...
}:
let
  cfg = config.my.services.whats-running;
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
  # file for units that NixOS itself defines (Jellyfin, Uptime Kuma, ...).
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
      nixos = fromNixos;
      compose.nod = "modules/services/nod.nix";
      spawned = [ ];
    }
  );
  run = "${pkgs.python3}/bin/python3 ${./whats_running.py}";
in
{
  options.my.services.whats-running = {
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
  };

  config = lib.mkIf cfg.enable {
    # In /etc, not in ExecStart: the list reads every unit's settings,
    # including this one's, and would otherwise depend on itself.
    environment.etc."whats-running.json".source = meta;

    systemd.services.whats-running-collect = {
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

    systemd.services.whats-running = {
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

    # Listens on 127.0.0.1; Tailscale Serve proxies HTTPS from the tailnet.
    networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
      port # What's running
    ];
  };
}
