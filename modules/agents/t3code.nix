# T3 Code: the control plane for Riley's coding agents (threads, approvals,
# diffs, a terminal), driven from his phone and by voice, with Qwen4 on
# PolyStrata (Minty) behind OpenCode as the default model.
# Riley's pick, Dec 23 2026: T3 Code on the desktop, Qwen4 connected,
# tailnet only, nothing public (docs/guides/t3code.md).
#
# - pkgs.t3code (the `t3` server and `t3code-desktop`) and pkgs.opencode both
#   come from the unstable pin (modules/system/overlays.nix). T3 Code needs
#   OpenCode 2.0.18 or newer for full support.
# - `t3 serve` runs as a user service (lingering on, like claude-remote) on
#   127.0.0.1 only. Tailscale Serve gives HTTPS on the same port of the tailnet
#   name (modules/network/tailscale.nix). T3's own `--tailscale-serve` is not
#   used: a second writer of Serve config races the hub and drops routes at
#   boot (docs/agents/nix-agent.md). `t3code-pair` reuses the hub's route.
# - OpenCode is limited to PolyStrata (enabled_providers). Without that, T3's
#   text generation (thread titles, branch names, commit messages) falls back to
#   OpenCode's own `opencode/big-pickle`, a model on OpenCode's public service.
# - Qwen4 is called only when you act in a thread. Provider update checks and
#   background compaction are off, and telemetry is Off (T3CODE_TELEMETRY_TIER
#   outranks the saved setting). T3 Connect (its relay) is never signed in.
# - `t3 serve` prints a one-time pairing token to stdout. The journal gateway
#   on the tailnet serves this desktop's journal with no sign-in, so stdout goes
#   to null. T3's own logs are in ~/.t3-service/userdata/logs.
# - The PolyStrata key is the agenix file secrets/cassini-hub-polystrata.age
#   (the removed hub's key, still accepted by PolyStrata). OpenCode reads it
#   from /run/agenix with {file:...}; it is never in the store or in git.
# - settings.json is written once, on first start, then belongs to the app
#   (Settings in the UI). Delete it to get the defaults below back.
#
# https://github.com/pingdotgg/t3code/tree/main/docs/user
# https://opencode.ai/docs/config/
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.agents.t3code;
  user = config.my.user;
  home = config.users.users.${user}.home;
  hp = config.my.monitoring.homepage.link;
  t3 = lib.getExe' pkgs.t3code "t3";
  # Not ~/.t3: the desktop app keeps its own server there, and two servers on
  # one home stop each other. The web app at the tailnet address is the one to use.
  baseDir = "${home}/.t3-service";
  polystrataUrl = "https://rileys-minty.taile9f484.ts.net:8090/v1";
  qwen4 = "qwen4-35b-a3b-ista-iq3xxs-q8t";
  secretPath = config.age.secrets.t3code-polystrata-key.path;

  # Same models as Minty's opencode.json (docs/guides/opencode.md). "limit" is
  # needed because OpenCode assumes 32,000 tokens of context without it.
  # small_model is Qwen4 too, so OpenCode's session titles never make PolyStrata
  # swap to another model.
  opencodeConfig = pkgs.writeText "t3code-opencode.json" (
    builtins.toJSON {
      "$schema" = "https://opencode.ai/config.json";
      enabled_providers = [ "polystrata" ];
      autoupdate = false;
      share = "disabled";
      compaction.background = false;
      provider.polystrata = {
        npm = "@ai-sdk/openai-compatible";
        name = "PolyStrata (Minty)";
        options = {
          baseURL = polystrataUrl;
          apiKey = "{file:${secretPath}}";
        };
        models = {
          ${qwen4} = {
            name = "Qwen4 (coding)";
            limit = {
              context = 262144;
              output = 8192;
            };
          };
          "qwen3.6-35b-a3b-ud-q3_k_m" = {
            name = "Qwen3.6 (prose)";
            limit = {
              context = 131072;
              output = 8192;
            };
          };
          "flint-40b-a2.5b-ud-q3_k_xl" = {
            name = "Flint";
            limit = {
              context = 262144;
              output = 8192;
            };
          };
        };
      };
      model = "polystrata/${qwen4}";
      small_model = "polystrata/${qwen4}";
    }
  );

  # First-start defaults for T3's settings.json. Riley's pick: new threads start
  # in "Auto-accept edits" (T3's own default is full-access).
  seedSettings = pkgs.writeText "t3code-settings.json" (
    builtins.toJSON {
      defaultRuntimeMode = "auto-accept-edits";
      # Nix owns the versions; T3 would otherwise check for provider updates.
      enableProviderUpdateChecks = false;
      autoUpdateProviders = false;
      defaultModelSelection = {
        instanceId = "opencode";
        model = "polystrata/${qwen4}";
      };
      providerInstances.opencode = {
        driver = "opencode";
        enabled = true;
      };
    }
  );

  seed = pkgs.writeShellScript "t3code-seed" ''
    set -eu
    dir=${baseDir}/userdata
    ${pkgs.coreutils}/bin/install -d -m 0700 ${baseDir} "$dir"
    if [ ! -e "$dir/settings.json" ]; then
      ${pkgs.coreutils}/bin/install -m 0600 ${seedSettings} "$dir/settings.json"
    fi
  '';

  # One command to pair a phone. It reuses the Serve route above, so it changes
  # no Tailscale config, and prints a QR code and a one-time link (5 minutes).
  pair = pkgs.writeShellScriptBin "t3code-pair" ''
    exec ${t3} pair --base-dir ${baseDir} --tailscale --tailscale-serve-port ${toString cfg.port} "$@"
  '';
in
{
  options.my.agents.t3code = {
    enable = lib.mkEnableOption "T3 Code, the control plane for coding agents, with Qwen4 from PolyStrata";
    port = lib.mkOption {
      type = lib.types.port;
      default = 3773;
      description = "T3 Code's port on 127.0.0.1. Tailscale Serve uses the same port on the tailnet.";
    };
  };

  config = lib.mkMerge [
    {
      # T3 Code: tailnet only, signed in by pairing (a one-time link). Declared even when off, so
      # network/tailscale turns the route off (tailscaled keeps a route until it is turned off).
      my.network.tailscale.routes = lib.mkOrder 620 [
        {
          inherit (cfg) port;
          on = cfg.enable;
        }
      ];
    }
    (lib.mkIf cfg.enable {
      assertions = [
        {
          assertion = config.my.network.tailscale.enable;
          message = "agents/t3code needs network/tailscale (nixctl enable network/tailscale)";
        }
      ];

      environment.systemPackages = [
        pkgs.t3code
        pkgs.opencode
        pair
      ];

      # So a terminal `opencode` on the desktop talks to PolyStrata too.
      environment.variables.OPENCODE_CONFIG = "${opencodeConfig}";

      age.secrets.t3code-polystrata-key = {
        file = ../../secrets/cassini-hub-polystrata.age;
        owner = user;
        mode = "0400";
      };

      # Start the user's services at boot, without a login.
      users.users.${user}.linger = true;

      # Homepage card (monitoring/homepage); the number keeps its place on the page.
      my.monitoring.homepage.cards.AI = lib.mkOrder 550 [
        (hp.card "T3 Code" {
          icon = hp.icon "robot";
          href = hp.serve cfg.port;
          description = "Agents from your phone: Qwen4 threads, approvals, diffs";
          siteMonitor = hp.local cfg.port "/.well-known/t3/environment";
        })
      ];

      # Phone alert when this stops answering (monitoring/whats-running).
      my.monitoring.whats-running.checks."T3 Code".url =
        "http://127.0.0.1:${toString cfg.port}/.well-known/t3/environment";

      systemd.user.services.t3code = {
        description = "T3 Code server (agents control plane, Qwen4 on PolyStrata)";
        wantedBy = [ "default.target" ];
        environment = {
          # Agents run commands here, so they need the normal system tools,
          # not the unit's minimal default PATH.
          PATH = lib.mkForce (
            lib.concatStringsSep ":" [
              "/run/wrappers/bin"
              "/etc/profiles/per-user/${user}/bin"
              "/run/current-system/sw/bin"
            ]
          );
          T3CODE_HOST = "127.0.0.1";
          T3CODE_PORT = toString cfg.port;
          T3CODE_NO_BROWSER = "1";
          T3CODE_TELEMETRY_TIER = "off";
          OPENCODE_CONFIG = "${opencodeConfig}";
        };
        serviceConfig = {
          WorkingDirectory = home;
          ExecStartPre = seed;
          ExecStart = "${t3} serve --base-dir ${baseDir}";
          # The pairing token is printed to stdout (see the top of this file).
          StandardOutput = "null";
          Restart = "always";
          RestartSec = 10;
        };
      };
    })
  ];
}
