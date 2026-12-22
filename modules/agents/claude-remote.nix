# Always-on Claude Code Remote Control on the desktop, so Riley's Claude
# chats can start sessions here at any time to read, edit, run and debug.
#
# Riley's picks, Dec 4 2026: a server that is always running and holds
# sessions open, on both machines; Claude Code from Nix (unstable pin) on
# this one. Minty (Linux Mint) gets the same service as a plain unit file.
#
# How it works: `claude remote-control` is a persistent server that accepts
# many sessions in one folder. It runs as a user service with lingering on,
# so it starts at boot without a login and comes back if it stops.
#
# One-time step by hand (the service has no terminal to ask on): run
# `claude` once in ~/duet-work to sign in with the Claude account and trust
# the folder, then `systemctl --user restart claude-remote-control`.
# Until the sign-in exists, the service stays skipped instead of failing.
# https://code.claude.com/docs/en/remote-control
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.agents.claude-remote;
  user = config.my.user;
  home = config.users.users.${user}.home;
  workDir = "${home}/${cfg.folder}";
in
{
  options.my.agents.claude-remote = {
    enable = lib.mkEnableOption "always-on Claude Code Remote Control server for Riley's Claude chats";
    folder = lib.mkOption {
      type = lib.types.str;
      default = "duet-work";
      description = "Folder under the user's home where sessions start (the same name Minty uses).";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ pkgs.claude-code ];

    # Start the user's services at boot, without a login.
    users.users.${user}.linger = true;

    systemd.tmpfiles.rules = [
      "d ${workDir} 0755 ${user} ${config.users.users.${user}.group} -"
    ];

    systemd.user.services.claude-remote-control = {
      description = "Claude Code Remote Control server (sessions from Riley's Claude chats)";
      wantedBy = [ "default.target" ];
      unitConfig = {
        # Linux keeps the Claude sign-in here; before it exists the server
        # can only fail, so skip it quietly.
        ConditionPathExists = "%h/.claude/.credentials.json";
      };
      environment = {
        # Sessions run commands here, so they need the normal system tools,
        # not the unit's minimal default PATH.
        PATH = lib.mkForce (
          lib.concatStringsSep ":" [
            "/run/wrappers/bin"
            "/etc/profiles/per-user/${user}/bin"
            "/run/current-system/sw/bin"
          ]
        );
      };
      serviceConfig = {
        WorkingDirectory = workDir;
        ExecStart = "${lib.getExe pkgs.claude-code} remote-control";
        # Server mode exits after about 10 minutes without network; come back.
        Restart = "always";
        RestartSec = 15;
      };
    };
  };
}
