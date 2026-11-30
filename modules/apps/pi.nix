# Pi coding agent, using the Spark server on port 8083.
# Config is /etc/nixos/pi so it is in this repo. PI_CODING_AGENT_DIR makes
# that the agent directory from any working directory.
# https://pi.dev/docs/latest/configuration
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.apps.pi;
  agentDir = "/etc/nixos/pi";
  sessionDir = "/home/${config.my.user}/.local/state/pi/sessions";
  # pi-memory defaults to ~/.pi/agent/memory, which this machine no longer uses.
  memoryDir = "/home/${config.my.user}/.local/state/pi/memory";

  piSparkKey = pkgs.writeShellApplication {
    name = "pi-spark-key";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      tr -d '\n\r' < /run/agenix/llama-api-key
    '';
  };

  # The store binary defaults to ~/.pi/agent. This wrapper is the `pi` on
  # PATH, so a shell that never sourced /etc/profile still uses the repo.
  pi = pkgs.writeShellScriptBin "pi" ''
    export PI_CODING_AGENT_DIR=${agentDir}
    export PI_CODING_AGENT_SESSION_DIR=${sessionDir}
    export PI_MEMORY_DIR=${memoryDir}
    exec ${lib.getExe pkgs.pi-coding-agent} "$@"
  '';
in
{
  options.my.apps.pi.enable = lib.mkEnableOption "Pi coding agent on Spark (port 8083)";

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.services.spark.enable;
        message = "apps/pi needs services/spark (nixctl enable services/spark)";
      }
    ];

    environment.sessionVariables = {
      PI_CODING_AGENT_DIR = agentDir;
      PI_CODING_AGENT_SESSION_DIR = sessionDir;
      PI_MEMORY_DIR = memoryDir;
    };

    environment.systemPackages = [
      pi
      piSparkKey
    ];
  };
}
