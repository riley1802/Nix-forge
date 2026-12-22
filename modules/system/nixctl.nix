# nixctl, the one command for changing this computer (script: tools/nixctl.sh).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  nixctl = pkgs.writeShellApplication {
    name = "nixctl";
    runtimeInputs = with pkgs; [
      config.nix.package
      coreutils
      diffutils
      findutils
      gawk
      git
      gnugrep
      gnused
      jq
      libnotify
      systemd
      util-linux
    ];
    text = builtins.readFile ../../tools/nixctl.sh;
  };
in
{
  environment.systemPackages = [ nixctl ];

  # nixctl applies changes without a password prompt, so an agent can use
  # it unattended. Anything that can run commands as this user can change
  # the whole system through it.
  security.sudo.extraRules = [
    {
      users = [ config.my.user ];
      commands = [
        {
          command = "/run/current-system/sw/bin/nixctl";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];

  # Comin deploys from its own clone. This keeps the repo that people and
  # nixctl work in from falling behind it.
  systemd.services.nixctl-sync = {
    description = "nixctl: get what is deployed into the config repo";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    # A deploy must not stop a run half-way through its git work.
    restartIfChanged = false;
    environment.NIXCTL_HOST = config.networking.hostName;
    serviceConfig = {
      Type = "oneshot";
      User = config.my.user;
      ExecStart = "${lib.getExe nixctl} sync";
      # 75: the repo is in use, or a clash already shown on the desktop.
      SuccessExitStatus = 75;
    };
  };
  systemd.timers.nixctl-sync = {
    wantedBy = [ "timers.target" ];
    timerConfig.OnCalendar = "*:0/5";
  };
}
