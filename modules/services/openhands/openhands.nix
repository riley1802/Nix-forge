# OpenHands: Riley's coding agent, in two copies of Agent Canvas (web page and
# agent server in one container, the agent running inside it). His picks,
# Dec 13 2026; design: docs/superpowers/specs/2026-12-09-openhands-design.md.
#
# - Day copy (8100): works in his projects folder.
# - Night copy (8101): sees only the night's work folders. Nothing starts it
#   yet; the night script is a later change.
# - Both are published on 127.0.0.1 only, with Tailscale Serve for the tailnet
#   (modules/network/tailscale.nix). No container socket, not privileged.
# - The image's user is uid 10001 and may use sudo inside the container. Podman
#   here is rootful, so that would be root: no-new-privileges switches it off.
# - Each copy makes its sign-in key and settings key once, in
#   /var/lib/openhands/{day,night}/env (root only, not in git). A deploy does
#   not restart the night copy, so a running night is not cut off.
#
# https://github.com/OpenHands/agent-canvas
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.openhands;
  image = "ghcr.io/openhands/agent-canvas:1.54.0@sha256:c7ef232b8084c18e211969e050ea32c5345312c65291731330b2845bda7054c4";
  stateDir = "/var/lib/openhands";
  nightWork = "${stateDir}/night/work";
  uid = 10001;
  user = config.my.user;

  instances = {
    day = {
      inherit (cfg.day) port;
      projects = cfg.day.projectsDir;
    };
    night = {
      inherit (cfg.night) port;
      projects = nightWork;
    };
  };

  envFile = name: "${stateDir}/${name}/env";

  container = name: instance: {
    inherit image;
    ports = [ "127.0.0.1:${toString instance.port}:8000" ];
    environmentFiles = [ (envFile name) ];
    environment = {
      AGENT_CANVAS_DISABLE_TELEMETRY = "1";
      OH_ENABLE_VSCODE = "false";
      # Git inside the container runs as openhands, and the repos Riley puts in
      # his projects folder belong to him. Without this git refuses them.
      GIT_CONFIG_COUNT = "1";
      GIT_CONFIG_KEY_0 = "safe.directory";
      GIT_CONFIG_VALUE_0 = "*";
    };
    volumes = [
      "openhands-${name}-data:/home/openhands/.openhands"
      "${instance.projects}:/projects"
    ];
    extraOptions = [ "--security-opt=no-new-privileges" ];
  };

  # The oci-containers unit: "<backend>-<name>".
  unit = name: {
    # Makes the sign-in key and the settings key once, before Podman reads the
    # env file. The sign-in key goes in under both names: Agent Canvas 1.54.0
    # only hands it to the agent server (OH_SESSION_API_KEYS_0) when it made
    # the key itself, so with LOCAL_BACKEND_API_KEY alone the API takes
    # requests with no key at all.
    preStart = lib.mkBefore ''
      if [ ! -s ${envFile name} ]; then
        (
          umask 077
          key="$(${pkgs.openssl}/bin/openssl rand -hex 32)"
          printf 'LOCAL_BACKEND_API_KEY=%s\nOH_SESSION_API_KEYS_0=%s\nOH_SECRET_KEY=%s\n' \
            "$key" "$key" \
            "$(${pkgs.openssl}/bin/openssl rand -hex 32)" > ${envFile name}.new
          mv ${envFile name}.new ${envFile name}
        )
      fi
    '';
    requires = [ "podman.socket" ];
    after = [
      "podman.socket"
      "network-online.target"
    ];
    # The first start pulls about 6.6 GB.
    wants = [ "network-online.target" ];
  };

  portOption =
    default:
    lib.mkOption {
      type = lib.types.port;
      inherit default;
      description = "Port on 127.0.0.1. Tailscale Serve uses the same port on the tailnet.";
    };
in
{
  options.my.services.openhands = {
    enable = lib.mkEnableOption "OpenHands, the day and night coding agent";
    day = {
      port = portOption 8100;
      projectsDir = lib.mkOption {
        type = lib.types.str;
        default = "/home/${user}/projects";
        description = "The folder the day agent can read and write.";
      };
    };
    night.port = portOption 8101;
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.services.podman.enable;
        message = "services/openhands runs in Podman; enable services/podman too";
      }
    ];

    # The same numbers as the user inside the image, so file ownership lines up.
    users.users.openhands = {
      isSystemUser = true;
      inherit uid;
      group = "openhands";
    };
    users.groups.openhands.gid = uid;

    virtualisation.oci-containers.containers = lib.mapAttrs' (
      name: instance: lib.nameValuePair "openhands-${name}" (container name instance)
    ) instances;

    systemd = {
      tmpfiles.rules = [
        "d ${stateDir} 0755 root root -"
        "d ${stateDir}/day 0700 root root -"
        "d ${stateDir}/night 0755 root root -"
        "d ${nightWork} 0750 openhands openhands -"
        # Both Riley and the day agent can write everything in the projects
        # folder, whichever of them made it.
        "d ${cfg.day.projectsDir} - ${user} users -"
        "A+ ${cfg.day.projectsDir} - - - - u:openhands:rwX,u:${user}:rwX,d:u:openhands:rwX,d:u:${user}:rwX"
      ];
      services = {
        podman-openhands-day = unit "day";
        podman-openhands-night = unit "night" // {
          restartIfChanged = false;
        };
      };
    };
  };
}
