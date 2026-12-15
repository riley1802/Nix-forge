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
# - The walls (Riley, Dec 14 2026; neither copy ever asks before an action, so
#   these are the whole limit, and the copies will not start without them):
#   * user namespaces (--userns=auto): root in a container is a number nobody
#     has on this desktop; a folder it may use is mounted idmapped, so what it
#     writes lands owned by rileyt (his shared folders) or openhands (the night's).
#   * the network wall (wall/): the internet and GitHub are open; the LAN, the
#     tailnet and this desktop are not, except PolyStrata, SearXNG, Crawl4AI and
#     the phone gate. Each copy has its own network, so no other container is
#     touched and the two copies cannot reach each other either. The desktop's
#     tailnet address in the options is checked at start (tailnet-check.sh).
#   * the only doors: /projects, /knowledge-base, the phone tools, and /repos
#     (read-only copies of Nix-forge and Cassini, refreshed every 10 minutes).
#   Prove them after a deploy: verify-boundaries.sh (needs root, from inside
#   both running containers); the rules alone: wall/test-wall.sh (no root).
# - Neither container can write to GitHub. The night script holds the write
#   token; the day agent reads with a read-only one and asks
#   openhands-pr-helper to open pull requests (day-pull-requests.md).
# - Both are published on 127.0.0.1 only, with Tailscale Serve for the tailnet
#   (modules/network/tailscale.nix). No container socket, not privileged.
# - The image's user is uid 10001 and may use sudo inside the container. That
#   is root only inside (see the walls), which is why no-new-privileges, the
#   old guard against it, is gone.
# - The day copy runs Qwen4 on Minty and never asks before an action (Riley's
#   pick, Dec 14 2026); the container's walls are what limit it.
#   `pkexec openhands-keys` fetches PolyStrata's key from Minty once;
#   openhands-day-configure then saves the model, the no-prompts setting and
#   the phone tools.
# - openhands-day-recover resumes a chat that filled the model's context.
# - Both copies run their own build of the image (image/: Agent Canvas plus the
#   tools in image/tools.list, and ssh), so both can use the phone tools on this
#   desktop for Cassini. They share one key, which runs phone-gate.py and
#   nothing else, from a container only. No Maestro: its flows can read any
#   file of rileyt's.
# - After changing the image line, run test-image.sh: the build refuses an
#   image the skills and pull request instructions were not checked against.
# - The tools in both images are one list, image/tools.list.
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
  modelPort = 8090;
  modelUrl = "https://${modelHost}:${toString modelPort}/v1";
  modelKey = "${stateDir}/polystrata.key";
  # GitHub write access: the night script and the PR helper only.
  writeToken = "${stateDir}/github-write.token";
  dayUrl = "http://127.0.0.1:${toString cfg.day.port}";

  python = "${pkgs.python3}/bin/python3";

  # ---------- proving the walls after each deploy (verify-run.sh) ----------
  # The deployed copy of verify-boundaries.sh, with the configure.py it reads
  # the phone tools server's name from.
  verifyScripts = pkgs.runCommand "openhands-verify-scripts" { } ''
    mkdir $out
    cp ${./verify-boundaries.sh} $out/verify-boundaries.sh
    cp ${./configure.py} $out/configure.py
  '';
  verifyLogs = "/var/log/openhands-verify";
  verifyPending = "/run/openhands-verify.pending";
  startVerify = "${pkgs.systemd}/bin/systemctl start --no-block openhands-verify.service";
  # A deploy during a night run left verify waiting; the night's end runs it.
  verifyIfPending = pkgs.writeShellScript "openhands-verify-if-pending" ''
    if [ -e ${verifyPending} ]; then ${startVerify}; fi
  '';

  # ---------- the containers' own networks and the wall around them ----------
  # Each copy has its own Podman network, so the two cannot reach each other (the
  # wall refuses all of 10.0.0.0/8 but each copy's own gateway) and the wall's
  # rules (wall/wall.nft.in) touch them and no other container on this desktop.
  networks = {
    day = {
      name = "openhands-day";
      bridge = "podman-ohd";
      subnet = "10.90.1.0/24";
      gateway = "10.90.1.1";
    };
    night = {
      name = "openhands-night";
      bridge = "podman-ohn";
      subnet = "10.90.2.0/24";
      gateway = "10.90.2.1";
    };
  };
  # The one shared network (10.90.0.0/24, bridge podman-oh) of an earlier
  # version of this module; removed when nothing is on it.
  legacyNetwork = "openhands";
  # Riley's list, Dec 14 2026: the tailnet and every private range.
  blockedRanges = "100.64.0.0/10, 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16";
  # The only ports of this desktop a container may use, by its tailnet address:
  # SearXNG and Crawl4AI (Tailscale Serve publishes them there).
  hostPorts = [
    8888
    11235
  ];
  wallRules =
    pkgs.runCommand "openhands-wall.nft"
      {
        NETS = lib.concatStringsSep " " (lib.mapAttrsToList (_: n: "${n.bridge}:${n.gateway}") networks);
        MINTY_IP = modelHostIp;
        MINTY_PORT = toString modelPort;
        DESKTOP_IP = cfg.wall.desktopTailnetIp;
        HOST_PORTS = lib.concatMapStringsSep ", " toString hostPorts;
        BLOCKED = blockedRanges;
      }
      ''
        bash ${./wall/make-wall.sh} ${./wall/wall.nft.in} > $out
      '';

  # ---------- who the container's user is on this desktop ----------
  # --userns=auto: the container's root and every user in it are numbers nobody
  # has on this desktop, so a break-out is nobody. A mounted folder is shown to
  # the container with its owner as the container's user (10001) through an
  # idmapped mount, and what the container writes there lands owned by that
  # owner: rileyt for the folders he shares, `openhands` for the night's.
  # Each triplet is <owner on disk>-<user inside the container>-<length>. The
  # leading @ makes the second number an id inside the container's user
  # namespace; without it Podman reads a raw host uid, which with
  # --userns=auto nobody can know ahead (a first version without @ showed every
  # file as nobody and refused every write). test_idmap.py pins this form and
  # idmap-probe.sh tries it on a real container.
  idmapTo =
    hostUid: hostGid:
    "idmap=uids=@${toString hostUid}-${toString uid}-1;gids=@${toString hostGid}-${toString uid}-1";
  rileytUid = config.users.users.${user}.uid;
  rileytGid = config.users.groups.${config.users.users.${user}.group}.gid;
  asRiley = idmapTo rileytUid rileytGid;
  asOpenhands = idmapTo uid uid;

  # ---------- the image both copies run ----------
  # Agent Canvas plus the tools in image/tools.list and the phone tools' ssh
  # client. Built here; there is nowhere to pull it from.
  phone = cfg.night.phoneTools || cfg.day.phoneTools;
  # Base image without its tag: a build takes a tag or a digest, not both.
  baseImage =
    let
      parts = builtins.match "([^:@]+):[^@]+(@.*)" image;
    in
    lib.concatStrings parts;
  # Only what goes into the image (not the test or verify scripts), so editing
  # those does not rebuild it.
  imageSource = lib.fileset.toSource {
    root = ./image;
    fileset = lib.fileset.unions [
      ./image/Containerfile
      ./image/install-tools.sh
      ./image/profile.sh
      ./image/gitignore
      ./image/tools.list
      ./image/recipes
      ./image/ssh_config
    ];
  };
  imageContext = pkgs.runCommand "openhands-image-context" { } ''
    bash ${./image/make-context.sh} ${imageSource} ${../../../minty/overnight-agent/phone-tools.sh} $out ${user}
  '';
  # What each copy sees at ~/.agents/skills (make-skills.sh): Riley's skills, the
  # planning skill, riley-core.md (loaded in every chat), and for the day copy
  # the pull request instructions.
  agentSkills = lib.fileset.toSource {
    root = ../../../agent-skills;
    fileset = lib.fileset.unions [
      ../../../agent-skills/skills
      ../../../agent-skills/riley-core.md
    ];
  };
  skillsFor =
    name:
    pkgs.runCommand "openhands-skills-${name}" { } ''
      bash ${./make-skills.sh} ${agentSkills} ${./skills} ${./day-pull-requests.md} ${./notes} $out ${name}
    '';
  # Named after its contents, so a change builds a new one. Each copy has its
  # own name: they can differ later without a migration.
  imageFor =
    name: "localhost/openhands-${name}:${builtins.substring 0 32 (baseNameOf "${imageContext}")}";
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
      GITHUB_TOKEN_FILE = writeToken;
      LLM_KEY_FILE = modelKey;
      LLM_BASE_URL = modelUrl;
      CODE_MODEL = model;
      REPORT_URL = "https://${modelHost}:8090";
      OPENHANDS_URL = "http://127.0.0.1:${toString cfg.night.port}";
    }
    // lib.optionalAttrs cfg.night.phoneTools { PHONE_SSH_HOST = "phone-host"; };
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
      projectsAs = asRiley;
    };
    night = {
      inherit (cfg.night) port;
      projects = nightWork;
      projectsAs = asOpenhands;
    };
  };

  envFile = name: "${stateDir}/${name}/env";

  container = name: instance: {
    image = imageFor name;
    # Built here (openhands-image-<name>.service); there is nowhere to pull it from.
    pull = "never";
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
      # :U hands the folder to the container's user, whose number on this
      # desktop is not 10001 any more.
      "openhands-${name}-data:/home/openhands/.openhands:U"
      # The doors, and nothing else: its projects, the knowledge folder, the
      # phone tools, and read-only copies of Riley's repos.
      "${instance.projects}:/projects:${instance.projectsAs}"
      "${cfg.knowledgeDir}:/knowledge-base:${asRiley}"
      "${cfg.repoCopiesDir}:/repos:ro"
    ]
    # The phone key and the desktop's host key. One key, shared: the day copy
    # reads the night copy's (read-only; it can only run phone-gate.py).
    ++ lib.optional cfg.${name}.phoneTools "${stateDir}/night/phone:/run/phone:ro,${asOpenhands}"
    # Riley's skills; riley-core.md and (day) how to ask for a pull request are
    # loaded into every chat.
    ++ [ "${skillsFor name}:/home/openhands/.agents/skills:ro" ];
    extraOptions = [
      "--network=${networks.${name}.name}"
      # Sudo works inside, and is root only inside: no no-new-privileges, and
      # this. Never take the second without keeping the first.
      "--userns=auto:size=65536"
      "--add-host=${modelHost}:${modelHostIp}"
      # SearXNG and Crawl4AI answer on the desktop's tailnet name; a container
      # cannot look the name up.
      "--add-host=${config.my.tailnetHost}:${cfg.wall.desktopTailnetIp}"
    ];
  };

  # The oci-containers unit: "<backend>-<name>".
  unit = name: {
    # The wall is required: a copy that never asks and has no wall must not run.
    requires = [
      "podman.socket"
      "openhands-image-${name}.service"
      "openhands-network-${name}.service"
      "openhands-wall.service"
    ]
    ++ lib.optional cfg.${name}.phoneTools "openhands-phone-key.service";
    # A wrong tailnet address does not stop a copy (it only breaks SearXNG and
    # Crawl4AI); the check fails red and tells ntfy instead.
    wants = [
      "network-online.target"
      "openhands-tailnet-check.service"
    ];
    after = [
      "podman.socket"
      "network-online.target"
      "openhands-image-${name}.service"
      "openhands-network-${name}.service"
      "openhands-wall.service"
    ]
    ++ lib.optional cfg.${name}.phoneTools "openhands-phone-key.service";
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
  };

  # Builds each copy's image once per change to image/ (see tools.list).
  imageServices = lib.mapAttrs' (
    name: _:
    lib.nameValuePair "openhands-image-${name}" {
      description = "OpenHands ${name} copy: build its image (tools.list, ssh)";
      path = [ config.virtualisation.podman.package ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      # Host network: this computer's DNS resolver is on loopback.
      script = ''
        podman image exists ${imageFor name} ||
          podman build --network=host --build-arg BASE=${baseImage} \
            -t ${imageFor name} -f ${imageContext}/Containerfile ${imageContext}
      '';
      serviceConfig = {
        Type = "oneshot";
        TimeoutStartSec = "2h";
      };
    }
  ) instances;

  # Makes each copy's Podman network match the options before the copy starts,
  # and removes the old shared one (network-ensure.sh). Not RemainAfterExit: it
  # runs again at each start of the copy, and only touches that copy's network
  # (so restarting the day copy never touches the night's).
  networkServices = lib.mapAttrs' (
    name: n:
    lib.nameValuePair "openhands-network-${name}" {
      description = "OpenHands ${name} copy: its own network (${n.subnet})";
      path = [
        config.virtualisation.podman.package
        pkgs.coreutils
        pkgs.jq
      ];
      restartIfChanged = false;
      # bash by its full path: a unit's PATH has only `path` and NixOS's
      # defaults, not bash (checks/openhands-unit-path.nix).
      script = "${pkgs.bash}/bin/bash ${./network-ensure.sh} ${n.name} ${n.subnet} ${n.gateway} ${n.bridge} ${legacyNetwork}";
      serviceConfig.Type = "oneshot";
    }
  ) networks;

  portOption =
    default:
    lib.mkOption {
      type = lib.types.port;
      inherit default;
      description = "Port on 127.0.0.1. Tailscale Serve uses the same port on the tailnet.";
    };
  phoneToolsOption =
    copy:
    lib.mkOption {
      type = lib.types.bool;
      default = config.my.dev.android-testing.enable && config.my.network.openssh.enable;
      defaultText = lib.literalExpression "Android testing and SSH are both on";
      description = ''
        Let the ${copy} copy test apps on this desktop's emulator and phone.
        Opens the SSH port to containers on this machine. Both copies use the
        same key, which can only run the phone gate.
      '';
    };
in
{
  options.my.services.openhands = {
    enable = lib.mkEnableOption "OpenHands, the day and night coding agent";
    day = {
      port = portOption 8100;
      phoneTools = phoneToolsOption "day";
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
      phoneTools = phoneToolsOption "night";
    };
    knowledgeDir = lib.mkOption {
      type = lib.types.str;
      default = "/home/${user}/knowledge-base";
      description = ''
        A plain folder both copies can read and write (/knowledge-base inside).
        Research notes are saved here with their source links. Files the agent
        writes there are owned by ${user}.
      '';
    };
    repoCopiesDir = lib.mkOption {
      type = lib.types.str;
      default = "${stateDir}/repos";
      description = ''
        Read-only copies of Nix-forge and Cassini, refreshed every 10 minutes
        (/repos inside, both copies). A task that changes a repo clones its own.
      '';
    };
    wall.desktopTailnetIp = lib.mkOption {
      type = lib.types.str;
      default = "100.84.132.3";
      description = ''
        This desktop's own tailnet address. A container may reach SearXNG and
        Crawl4AI there and no other port of the desktop.
      '';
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
    users.users.containers = {
      # Podman's --userns=auto takes each container's numbers from the range of
      # this name in /etc/subuid and /etc/subgid. Nobody logs in as it.
      isSystemUser = true;
      group = "containers";
      description = "the numbers Podman gives containers (--userns=auto)";
      subUidRanges = [
        {
          startUid = 2147483647;
          count = 2147483648;
        }
      ];
      subGidRanges = [
        {
          startGid = 2147483647;
          count = 2147483648;
        }
      ];
    };
    users.groups.containers = { };

    environment.systemPackages = [ openhandsKeys ];

    # What both images are built from: nix build .#nixosConfigurations.nixos.config.system.build.openhandsImageContext
    system.build.openhandsImageContext = imageContext;

    # The phone key's one line, beside the usual authorized_keys.
    services.openssh.authorizedKeysFiles = lib.optional phone "${stateDir}/ssh/%u";
    # The containers come in on their own bridge, not tailscale0. Keys only; no
    # passwords (modules/network/openssh.nix). What reaches the NixOS firewall
    # first passed the wall (wall/wall.nft.in), which has the same short list:
    # the phone gate, DNS, and SearXNG and Crawl4AI by the tailnet address.
    networking.firewall.interfaces = lib.mapAttrs' (
      _: n:
      lib.nameValuePair n.bridge {
        allowedTCPPorts = lib.optional phone 22 ++ [ 53 ] ++ hostPorts;
        allowedUDPPorts = [ 53 ];
      }
    ) networks;

    # What the wall loads, to read or to try: see wall/test-wall.sh.
    system.build.openhandsWall = wallRules;

    virtualisation.oci-containers.containers = lib.mapAttrs' (
      name: instance: lib.nameValuePair "openhands-${name}" (container name instance)
    ) instances;

    systemd = {
      tmpfiles.rules = [
        "d ${stateDir} 0755 root root -"
        "d ${stateDir}/day 0700 root root -"
        "d ${stateDir}/night 0755 root root -"
        "d ${nightWork} 0750 openhands openhands -"
        # The knowledge folder: Riley's, plain, no history.
        "d ${cfg.knowledgeDir} 0775 ${user} users -"
        # Read-only copies of the repos (openhands-repo-copies); the containers
        # see them as "other", so anyone may read.
        "d ${cfg.repoCopiesDir} 0755 openhands openhands -"
        # The night script's clones and logs; Riley can read them.
        "d ${nightDir} 0750 openhands users -"
        # overnight-gate (as Riley) leaves the start signal here.
        "d ${triggerDir} 0770 openhands users -"
        # Both Riley and the day agent can write everything in the agent's
        # folder, whichever of them made it.
        "d ${cfg.day.projectsDir} - ${user} users -"
        "A+ ${cfg.day.projectsDir} - - - - u:openhands:rwX,u:${user}:rwX,d:u:openhands:rwX,d:u:${user}:rwX"
      ];
      services =
        imageServices
        // networkServices
        // {
          podman-openhands-day = unit "day";
          podman-openhands-night = (unit "night") // {
            restartIfChanged = false;
          };

          # The desktop's tailnet address in the options must be the real one:
          # SearXNG's and Crawl4AI's doors in the wall and the containers' hosts
          # entry use it. Red here (and ntfy) when it is not. Not a reason to stop
          # a copy. Also run at the start of each night.
          openhands-tailnet-check = {
            description = "OpenHands: the desktop's tailnet address is the one in the options";
            wantedBy = [ "multi-user.target" ];
            after = [
              "tailscaled.service"
              "network-online.target"
            ];
            path = [
              config.services.tailscale.package
              pkgs.coreutils
            ];
            environment.EXPECTED_IP = cfg.wall.desktopTailnetIp;
            unitConfig.OnFailure = [ "openhands-tailnet-alert.service" ];
            serviceConfig = {
              Type = "oneshot";
              ExecStart = "${pkgs.bash}/bin/bash ${./tailnet-check.sh}";
              TimeoutStartSec = "3min";
            };
          };
          openhands-tailnet-alert = {
            description = "OpenHands: post a wrong tailnet address to ntfy";
            path = [
              pkgs.coreutils
              pkgs.curl
              pkgs.gnused
              config.systemd.package
            ];
            environment = {
              NTFY_URL = "http://127.0.0.1:2586";
              NTFY_TOPIC = "overnight";
              NTFY_TOKEN_FILE = cfg.overnight.ntfyTokenFile;
            };
            script = ''
              msg="$(journalctl --no-pager -o cat -n 5 -u openhands-tailnet-check.service | tail -c 1200)"
              exec ${pkgs.bash}/bin/bash ${./ntfy-alert.sh} "OpenHands: the desktop's tailnet address changed" \
                "''${msg:-see journalctl -u openhands-tailnet-check.service}"
            '';
            serviceConfig.Type = "oneshot";
          };
          # Proves the walls from inside both running containers after each
          # deploy, as root (verify-run.sh). Quiet unless a check fails; waits
          # for the end of a night run. Log: ${verifyLogs}/latest.log.
          openhands-verify = {
            description = "OpenHands: prove the walls after a deploy (verify-boundaries.sh)";
            path = [
              config.virtualisation.podman.package
              config.services.tailscale.package
              pkgs.curl
              pkgs.gawk
              pkgs.iproute2
            ];
            environment = {
              VERIFY_SCRIPT = "${verifyScripts}/verify-boundaries.sh";
              ALERT_SCRIPT = "${./ntfy-alert.sh}";
              LOG_DIR = verifyLogs;
              PENDING = verifyPending;
              OWNER_USER = user;
              NTFY_URL = "http://127.0.0.1:2586";
              NTFY_TOPIC = "deploy";
              NTFY_TOKEN_FILE = cfg.overnight.ntfyTokenFile;
            };
            # A switch must not restart or stop a run in progress.
            restartIfChanged = false;
            stopIfChanged = false;
            serviceConfig = {
              Type = "oneshot";
              UMask = "0022";
              LogsDirectory = "openhands-verify";
              ExecStart = "${pkgs.bash}/bin/bash ${./verify-run.sh}";
              TimeoutStartSec = "20min";
            };
          };
          # After each Comin deploy (modules/core/deploy-report.nix): the report
          # has waited for the switch to settle; verify runs next, whether or
          # not GitHub answered.
          "deploy-report@".serviceConfig.ExecStopPost = [ "-${startVerify}" ];
          # The wall around the containers. Required by both copies; a change to
          # the rules is a reload (one transaction, no gap), never a stop, so the
          # night copy is not cut off.
          openhands-wall = {
            description = "OpenHands: the network wall around the containers";
            wantedBy = [ "multi-user.target" ];
            restartIfChanged = false;
            reloadIfChanged = true;
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              ExecStart = "${pkgs.nftables}/bin/nft -f ${wallRules}";
              ExecReload = "${pkgs.nftables}/bin/nft -f ${wallRules}";
              ExecStop = "-${pkgs.nftables}/bin/nft delete table inet openhands_wall";
            };
          };

          # Read-only copies of Nix-forge and Cassini for both copies to read.
          openhands-repo-copies = {
            description = "OpenHands: refresh the read-only copies of Nix-forge and Cassini";
            path = with pkgs; [
              bash
              coreutils
              git
            ];
            environment = {
              REPOS_DIR = cfg.repoCopiesDir;
              REPO_LIST = "riley1802/Nix-forge riley1802/Cassini";
            };
            serviceConfig = {
              Type = "oneshot";
              User = "openhands";
              # GH_TOKEN, the read-only token (not in git); "-" so it still runs
              # when the keys have not been saved yet (public repos only then).
              EnvironmentFile = "-${envFile "day"}";
              ExecStart = "${pkgs.bash}/bin/bash ${./repo-copies.sh}";
              TimeoutStartSec = "9min";
            };
          };

          openhands-phone-key = lib.mkIf phone {
            description = "OpenHands: the key both copies use for the phone tools";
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
              CONTAINER_NET = lib.concatMapStringsSep "," (n: n.subnet) (lib.attrValues networks);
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
              # Red and an ntfy now if the desktop's tailnet address changed.
              "-+${pkgs.systemd}/bin/systemctl start openhands-tailnet-check.service"
            ];
            # A deploy during the night left verify waiting (verify-run.sh).
            serviceConfig.ExecStopPost = [ "-+${verifyIfPending}" ];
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
            description = "OpenHands day copy: model, no-prompts and phone tool settings";
            wantedBy = [ "podman-openhands-day.service" ];
            partOf = [ "podman-openhands-day.service" ];
            after = [ "podman-openhands-day.service" ];
            unitConfig.ConditionPathExists = modelKey;
            environment = {
              OPENHANDS_URL = dayUrl;
              MODEL = model;
              MODEL_BASE_URL = modelUrl;
              MODEL_KEY_FILE = modelKey;
            }
            # The phone tools, as in the night copy (see ssh_config in the image).
            // lib.optionalAttrs cfg.day.phoneTools { PHONE_HOST = "phone-host"; };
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
      timers.openhands-repo-copies = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "1min";
          OnUnitActiveSec = "10min";
        };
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
