# OpenHands: Riley's coding agent, in two copies of Agent Canvas (web page and
# agent server in one container, the agent running inside it). His picks,
# Dec 13 2026; design: docs/superpowers/specs/2026-12-09-openhands-design.md.
#
# - Day copy (8100): works in its own folder, ~/agent-projects, on its own
#   clones. Not his projects folder: the agent can plant git hooks, and his own
#   git would run them as him (his pick, Dec 13 2026).
# - Night copy (8101): sees only the night's work folders. The night script
#   (overnight/overnight.sh, openhands-overnight.service) drives it on the
#   host, when Minty says to start (minty/overnight-agent).
# - Neither container can write to GitHub. The night script holds the write
#   token; the day agent reads with a read-only one and asks
#   openhands-pr-helper to open pull requests (day-pull-requests.md).
# - Both are published on 127.0.0.1 only, with Tailscale Serve for the tailnet
#   (modules/network/tailscale.nix). No container socket, not privileged.
# - The image's user is uid 10001 and may use sudo inside the container. Podman
#   here is rootful, so that would be root: no-new-privileges switches it off.
# - The day copy runs Qwen4 on Minty and asks before actions the
#   model rates high-risk.
#   `pkexec openhands-keys` fetches PolyStrata's key from Minty once;
#   openhands-day-configure then saves the model and approval settings.
# - openhands-day-recover resumes a chat that filled the model's context.
# - The night copy runs its own build of the image (night-image: ssh added), so
#   it can use the phone tools on this desktop for Cassini. Its key runs
#   phone-gate.py and nothing else, from a container only. No Maestro there:
#   its flows can read any file of rileyt's.
# - After changing the image line, run test-image.sh: the build refuses an
#   image the pull request instructions were not checked against.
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

  # Qwen4 on Minty's PolyStrata server. A container cannot look up tailnet
  # names (this computer's resolver is on loopback), so the name is given.
  model = "openai/qwen4-35b-a3b-ista-iq3xxs-q8t-256k";
  modelHost = "rileys-minty.taile9f484.ts.net";
  modelHostIp = "100.117.150.108";
  modelUrl = "https://${modelHost}:8090/v1";
  modelKey = "${stateDir}/polystrata.key";
  # GitHub write access: the night script and the PR helper only.
  writeToken = "${stateDir}/github-write.token";
  dayUrl = "http://127.0.0.1:${toString cfg.day.port}";

  python = "${pkgs.python3}/bin/python3";

  # ---------- the night copy's phone tools ----------
  phone = cfg.night.phoneTools;
  # Base image without its tag: a build takes a tag or a digest, not both.
  baseImage =
    let
      parts = builtins.match "([^:@]+):[^@]+(@.*)" image;
    in
    lib.concatStrings parts;
  containerfile = pkgs.writeText "Containerfile" ''
    FROM ${baseImage}
    USER 0
    RUN apt-get update && apt-get install -y --no-install-recommends openssh-client && rm -rf /var/lib/apt/lists/*
    COPY ssh_config /etc/ssh/ssh_config.d/phone.conf
    COPY phone-tools /usr/local/bin/phone-tools
    RUN chmod 0644 /etc/ssh/ssh_config.d/phone.conf && chmod 0755 /usr/local/bin/phone-tools
    ENV PHONE_HOST=phone-host PHONE_KEY=/run/phone/key
    USER ${toString uid}
  '';
  nightContext = pkgs.runCommand "openhands-night-image-context" { } ''
    mkdir $out
    cp ${containerfile} $out/Containerfile
    sed "s/User rileyt/User ${user}/" ${./night-image/ssh_config} >$out/ssh_config
    cp ${../../../minty/overnight-agent/phone-tools.sh} $out/phone-tools
  '';
  # Named after its contents, so a change builds a new one.
  nightImage = "localhost/openhands-night:${builtins.substring 0 32 (baseNameOf "${nightContext}")}";
  # Building the system runs the stand-in check for the resume script.
  recover = pkgs.runCommand "openhands-recover.py" { } ''
    cp ${./recover.py} recover.py
    cp ${./test_recover.py} test_recover.py
    ${python} -B test_recover.py
    cp recover.py $out
  '';

  openhandsKeys = pkgs.writeShellApplication {
    name = "openhands-keys";
    runtimeInputs = with pkgs; [
      coreutils
      gh
      gnugrep
      openssh
      systemd
      util-linux
    ];
    runtimeEnv = {
      OPENHANDS_STATE = stateDir;
      OWNER_USER = user;
    };
    # The token checks the night's preflight makes, so both agree.
    text = builtins.readFile ./overnight/token.sh + builtins.readFile ./keys.sh;
  };

  # The night script and what it needs (see overnight/overnight.sh).
  nightDir = "${stateDir}/overnight";
  triggerDir = "${stateDir}/trigger";
  gate = pkgs.writeShellApplication {
    name = "overnight-gate";
    runtimeInputs = with pkgs; [
      coreutils
      systemd
    ];
    runtimeEnv.TRIGGER_DIR = triggerDir;
    text = builtins.readFile ./overnight/gate.sh;
  };
  nightService = description: arguments: {
    inherit description;
    path = with pkgs; [
      bash
      coreutils
      curl
      findutils
      gawk
      gh
      git
      gnugrep
      gnused
      jq
      python3
      util-linux
    ];
    environment = {
      HOME = nightDir;
      OVERNIGHT_STATE = nightDir;
      OVERNIGHT_WORK = nightWork;
      SKILL_FILE = "${../../../agent-skills/skills/overnight-agent/SKILL.md}";
      GITHUB_TOKEN_FILE = writeToken;
      LLM_KEY_FILE = modelKey;
      LLM_BASE_URL = modelUrl;
      CODE_MODEL = model;
      REPORT_URL = "https://${modelHost}:8090";
      OPENHANDS_URL = "http://127.0.0.1:${toString cfg.night.port}";
    }
    // lib.optionalAttrs phone { PHONE_SSH_HOST = "phone-host"; };
    # A merge during the night must not restart the run.
    restartIfChanged = false;
    serviceConfig = {
      Type = "oneshot";
      User = "openhands";
      # The night container's sign-in key.
      EnvironmentFile = envFile "night";
      LoadCredential = "ntfy:${cfg.overnight.ntfyTokenFile}";
      ExecStart = "${pkgs.bash}/bin/bash ${./overnight}/overnight.sh ${arguments}";
      # The script stops itself at 8 AM; this only catches a hang.
      TimeoutStartSec = "23h";
    };
  };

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
    image = if name == "night" && phone then nightImage else image;
    # The night image is built here; there is nowhere to pull it from.
    pull = if name == "night" && phone then "never" else "missing";
    ports = [ "127.0.0.1:${toString instance.port}:8000" ];
    environmentFiles = [ (envFile name) ];
    environment = {
      AGENT_CANVAS_DISABLE_TELEMETRY = "1";
      OH_ENABLE_VSCODE = "false";
      # Git inside the container runs as openhands, and the repos Riley clones
      # into the agent's folder belong to him. Without this git refuses them.
      GIT_CONFIG_COUNT = "1";
      GIT_CONFIG_KEY_0 = "safe.directory";
      GIT_CONFIG_VALUE_0 = "*";
    }
    # The day agent pulls with its read-only token (GH_TOKEN, in its env file),
    # and commits under its own name.
    // lib.optionalAttrs (name == "day") {
      GIT_AUTHOR_NAME = "OpenHands day agent";
      GIT_AUTHOR_EMAIL = "openhands@localhost";
      GIT_COMMITTER_NAME = "OpenHands day agent";
      GIT_COMMITTER_EMAIL = "openhands@localhost";
      GIT_CONFIG_COUNT = "2";
      GIT_CONFIG_KEY_1 = "credential.https://github.com.helper";
      GIT_CONFIG_VALUE_1 = ''!f() { echo username=x-access-token; echo "password=$GH_TOKEN"; }; f'';
    };
    volumes = [
      "openhands-${name}-data:/home/openhands/.openhands"
      "${instance.projects}:/projects"
    ]
    # The phone key and the desktop's host key.
    ++ lib.optional (name == "night" && phone) "${stateDir}/night/phone:/run/phone:ro"
    # Loaded into every day chat: how to ask for a pull request.
    ++ lib.optional (
      name == "day"
    ) "${./day-pull-requests.md}:/home/openhands/.agents/skills/pull-requests.md:ro";
    extraOptions = [
      "--security-opt=no-new-privileges"
      "--add-host=${modelHost}:${modelHostIp}"
    ];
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
        default = "/home/${user}/agent-projects";
        description = ''
          The folder the day agent can read and write. Keep it apart from
          folders where git or scripts are run on the host.
        '';
      };
    };
    night = {
      port = portOption 8101;
      phoneTools = lib.mkOption {
        type = lib.types.bool;
        default = config.my.dev.android-testing.enable && config.my.network.openssh.enable;
        defaultText = lib.literalExpression "Android testing and SSH are both on";
        description = ''
          Let the night copy test apps on this desktop's emulator and phone.
          Opens the SSH port to containers on this machine.
        '';
      };
    };
    overnight = {
      triggerKeys = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "ssh-ed25519 AAAA... overnight-start" ];
        description = ''
          SSH public keys that may start the night's run and ask whether it is
          still going, and nothing else (command="overnight-gate",restrict).
        '';
      };
      ntfyTokenFile = lib.mkOption {
        type = lib.types.str;
        default = "/run/agenix/ntfy-passwords";
        description = "File with the apps user's line `apps_token = ...`, for failure alerts.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.services.podman.enable;
        message = "services/openhands runs in Podman; enable services/podman too";
      }
      {
        assertion = cfg.overnight.triggerKeys == [ ] || config.services.openssh.enable;
        message = "services/openhands: overnight.triggerKeys needs the SSH server";
      }
      {
        assertion = lib.trim (builtins.readFile ./tested-image) == image;
        message = "services/openhands: the image changed since it was checked; run bash modules/services/openhands/test-image.sh";
      }
      {
        assertion = builtins.match "[^:@]+@sha256:[0-9a-f]{64}" baseImage != null;
        message = "services/openhands: the night image's base still has a tag or has no digest: ${baseImage}";
      }
      {
        assertion = !phone || (config.my.dev.android-testing.enable && config.services.openssh.enable);
        message = "services/openhands: night.phoneTools needs dev/android-testing and the SSH server";
      }
      {
        # "podman+" is iptables' wildcard; nftables spells it "podman*".
        assertion = !phone || !config.networking.nftables.enable;
        message = "services/openhands: the phone tools' firewall rule is written for the iptables firewall";
      }
    ];

    users = {
      users = {
        # Minty's start key: overnight-gate and nothing else.
        ${user}.openssh.authorizedKeys.keys = map (
          key: ''command="${gate}/bin/overnight-gate",restrict ${key}''
        ) cfg.overnight.triggerKeys;

        # The same numbers as the user inside the image, so file ownership lines up.
        openhands = {
          isSystemUser = true;
          inherit uid;
          group = "openhands";
        };
      };
      groups.openhands.gid = uid;
    };

    environment.systemPackages = [ openhandsKeys ];

    # The phone key's one line, beside the usual authorized_keys.
    services.openssh.authorizedKeysFiles = lib.optional phone "${stateDir}/ssh/%u";
    # Containers come in on Podman bridges, not tailscale0. Keys only; no
    # passwords (modules/network/openssh.nix).
    networking.firewall.interfaces."podman+".allowedTCPPorts = lib.optional phone 22;

    virtualisation.oci-containers.containers = lib.mapAttrs' (
      name: instance: lib.nameValuePair "openhands-${name}" (container name instance)
    ) instances;

    systemd = {
      tmpfiles.rules = [
        "d ${stateDir} 0755 root root -"
        "d ${stateDir}/day 0700 root root -"
        "d ${stateDir}/night 0755 root root -"
        "d ${nightWork} 0750 openhands openhands -"
        # The night script's clones and logs; Riley can read them.
        "d ${nightDir} 0750 openhands users -"
        # overnight-gate (as Riley) leaves the start signal here.
        "d ${triggerDir} 0770 openhands users -"
        # Both Riley and the day agent can write everything in the agent's
        # folder, whichever of them made it.
        "d ${cfg.day.projectsDir} - ${user} users -"
        "A+ ${cfg.day.projectsDir} - - - - u:openhands:rwX,u:${user}:rwX,d:u:openhands:rwX,d:u:${user}:rwX"
      ];
      services = {
        podman-openhands-day = unit "day";
        podman-openhands-night =
          lib.recursiveUpdate (unit "night") {
            requires = [
              "podman.socket"
            ]
            ++ lib.optionals phone [
              "openhands-night-image.service"
              "openhands-phone-key.service"
            ];
            after = [
              "podman.socket"
              "network-online.target"
            ]
            ++ lib.optionals phone [
              "openhands-night-image.service"
              "openhands-phone-key.service"
            ];
          }
          // {
            restartIfChanged = false;
          };

        openhands-night-image = lib.mkIf phone {
          description = "OpenHands night copy: build its image (adds ssh)";
          path = [ config.virtualisation.podman.package ];
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          # Host network: this computer's DNS resolver is on loopback.
          script = ''
            podman image exists ${nightImage} ||
              podman build --network=host -t ${nightImage} -f ${nightContext}/Containerfile ${nightContext}
          '';
          serviceConfig = {
            Type = "oneshot";
            TimeoutStartSec = "1h";
          };
        };

        openhands-phone-key = lib.mkIf phone {
          description = "OpenHands night copy: its key for the phone tools";
          path = with pkgs; [
            coreutils
            openssh
          ];
          wants = [ "sshd.service" ];
          after = [
            "sshd.service"
            "sshd-keygen.service"
            "systemd-tmpfiles-setup.service"
          ];
          environment = {
            OPENHANDS_STATE = stateDir;
            OWNER_USER = user;
            HOST_KEY_FILE = "/etc/ssh/ssh_host_ed25519_key.pub";
            NIGHT_UID = toString uid;
            GATE_COMMAND = "${python} -I ${./phone-gate.py} /run/current-system/sw/bin/android-remote-gate";
          };
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${pkgs.bash}/bin/bash ${./phone-key.sh}";
          };
        };

        openhands-overnight = lib.recursiveUpdate (nightService "OpenHands: the night's work" "") {
          serviceConfig.ExecStartPre = [
            "-${pkgs.coreutils}/bin/rm -f ${triggerDir}/start"
            # A deploy leaves the night copy running as it was; each night
            # starts it fresh. The script waits for it to answer.
            # "-": if it will not start, the script still runs and raises the alert.
            "-+${pkgs.systemd}/bin/systemctl restart podman-openhands-night.service"
          ];
        };
        openhands-overnight-check = nightService "OpenHands: list tonight's work, run nothing" "--check";

        # Pushes an agent/ branch and opens its pull request when the day agent
        # leaves a request in its folder.
        openhands-pr-helper = {
          description = "OpenHands day copy: open the pull requests it asks for";
          # A request that stays put would otherwise restart this without end,
          # using up GitHub's hourly limit.
          startLimitIntervalSec = 600;
          startLimitBurst = 20;
          path = with pkgs; [
            bash
            coreutils
            curl
            gh
            git
            gnugrep
            gnused
            jq
            python3
          ];
          environment = {
            PROJECTS = "/run/openhands-pr-helper/projects";
            PR_STATE = "/var/lib/openhands-pr-helper";
            GITHUB_TOKEN_FILE = writeToken;
            LLM_KEY_FILE = modelKey;
          };
          serviceConfig = {
            Type = "oneshot";
            User = "openhands";
            EnvironmentFile = envFile "day";
            StateDirectory = "openhands-pr-helper";
            RuntimeDirectory = "openhands-pr-helper";
            # Riley's home is closed to this user, so only the agent's folder is
            # mounted into the service.
            BindPaths = "${cfg.day.projectsDir}:/run/openhands-pr-helper/projects";
            ExecStart = "${pkgs.bash}/bin/bash ${./overnight}/pr-helper.sh";
            TimeoutStartSec = "15min";
          };
        };

        # Skipped until openhands-keys has fetched the model's key.
        openhands-day-configure = {
          description = "OpenHands day copy: model and approval settings";
          wantedBy = [ "podman-openhands-day.service" ];
          partOf = [ "podman-openhands-day.service" ];
          after = [ "podman-openhands-day.service" ];
          unitConfig.ConditionPathExists = modelKey;
          environment = {
            OPENHANDS_URL = dayUrl;
            MODEL = model;
            MODEL_BASE_URL = modelUrl;
            MODEL_KEY_FILE = modelKey;
          };
          serviceConfig = {
            Type = "oneshot";
            # Stays active, so a deploy that changes these settings runs it again.
            RemainAfterExit = true;
            User = "openhands";
            EnvironmentFile = envFile "day";
            ExecStart = "${python} ${./configure.py}";
          };
        };

        openhands-day-recover = {
          description = "OpenHands day copy: resume a chat that filled the context";
          environment.OPENHANDS_URL = dayUrl;
          serviceConfig = {
            Type = "oneshot";
            User = "openhands";
            EnvironmentFile = envFile "day";
            StateDirectory = "openhands-recover";
            # Once a minute: keep "Starting..." lines out of the journal.
            LogLevelMax = "notice";
            ExecStart = "${python} ${recover}";
          };
        };
      };
      paths.openhands-pr-helper = {
        wantedBy = [ "paths.target" ];
        pathConfig.PathExistsGlob = "${cfg.day.projectsDir}/.pr-requests/*.md";
      };
      paths.openhands-overnight = {
        wantedBy = [ "paths.target" ];
        pathConfig.PathExists = "${triggerDir}/start";
      };
      timers.openhands-day-recover = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnActiveSec = "2min";
          OnUnitActiveSec = "1min";
        };
      };
    };
  };
}
