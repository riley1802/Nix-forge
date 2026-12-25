# App controls: lets the login user start, stop and restart a fixed list of
# app services without a password (Riley's yes, Dec 24 2026), so the buttons on
# the app cards in Cassini on Minty work over SSH. This is not root:
# every other unit and every other action (enable, disable, edit, reset-failed,
# daemon-reload, power) still asks for a password.
#
# Run it as plain `systemctl restart sonarr.service`, not through pkexec: the
# rule is on systemd's own check for the calling user.
# https://www.freedesktop.org/software/polkit/docs/latest/polkit.8.html
{ config, lib, ... }:
let
  cfg = config.my.system.app-controls;
  verbs = [
    "start"
    "stop"
    "restart"
  ];
in
{
  options.my.system.app-controls = {
    enable = lib.mkEnableOption "password-free start, stop and restart of a fixed list of app services";

    units = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "[A-Za-z0-9@_.-]+\\.service");
      default = [
        # Media
        "jellyfin.service"
        "seerr.service"
        "sonarr.service"
        "radarr.service"
        "lidarr.service"
        "bazarr.service"
        "prowlarr.service"
        "qbittorrent.service"
        "cleanuparr.service"
        # Immich
        "immich-server.service"
        "immich-machine-learning.service"
        "redis-immich.service"
        # FreshRSS; nginx serves nothing else
        "phpfpm-freshrss.service"
        "nginx.service"
        # Other apps
        "vaultwarden.service"
        "n8n.service"
        "ntfy-sh.service"
        "searx.service"
        "podman-crawl4ai.service"
        "rust-server.service"
        # Monitoring
        "homepage-dashboard.service"
        "whats-running.service"
        "whats-running-collect.service"
        "whats-running-alert.service"
        "prometheus-node-exporter.service"
        "systemd-journal-gatewayd.service"
      ];
      description = "Services the login user may start, stop and restart with no password. Full names, ending in .service.";
    };
  };

  config = lib.mkIf cfg.enable {
    security.polkit.extraConfig = ''
      // Written by modules/system/app-controls.nix.
      polkit.addRule(function(action, subject) {
        var units = ${builtins.toJSON cfg.units};
        var verbs = ${builtins.toJSON verbs};
        if (action.id == "org.freedesktop.systemd1.manage-units" &&
            subject.user == ${builtins.toJSON config.my.user} &&
            verbs.indexOf(action.lookup("verb")) >= 0 &&
            units.indexOf(action.lookup("unit")) >= 0) {
          return polkit.Result.YES;
        }
      });
    '';
  };
}
