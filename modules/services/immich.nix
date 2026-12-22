# Immich photo library. Web page on port 2283.
{ config, lib, ... }:
let
  cfg = config.my.services.immich;
in
{
  options.my.services.immich.enable = lib.mkEnableOption "Immich";

  config = lib.mkIf cfg.enable {
    # Phone alert when this stops answering (services/whats-running).
    my.services.whats-running.checks.Immich = {
      url = "http://127.0.0.1:2283/api/server/ping";
      unit = "immich-server.service";
    };

    assertions = [
      {
        assertion = config.my.hardware.disks.enable;
        message = "services/immich needs hardware/disks (nixctl enable hardware/disks)";
      }
    ];

    # Immich package version and overlay rationale: modules/core/overlays.nix.
    #
    # The process listens on 127.0.0.1:2283. Tailscale Serve in
    # modules/network/tailscale.nix presents HTTPS for config.my.tailnetHost:2283
    # and proxies here. The phone app uses that URL. openFirewall stays
    # false: that option would open the port on every interface. TCP 2283
    # is accepted on tailscale0 only. The home LAN and the VPN stay closed.
    #
    # Photos live in /vault/immich, mode 0700, owned by the immich user and
    # group the module creates. Postgres data stays on the root NVMe at the
    # module default. Redis is the module's local unix socket. Machine
    # learning stays enabled and runs on CPU. The module already sets
    # MACHINE_LEARNING_WORKERS to 1. accelerationDevices stays at the empty
    # default, which turns PrivateDevices on. The RTX 3050 runs the desktop.
    # settings stays at the module default, null, so the first visit creates
    # the admin account in the web UI. Do that at http://127.0.0.1:2283
    # before an untrusted device is on the tailnet, and leave open registration
    # disabled.
    # https://docs.immich.app/
    # https://docs.immich.app/features/mobile-backup
    services.immich = {
      enable = true;
      host = "127.0.0.1";
      port = 2283;
      mediaLocation = "/vault/immich";
      openFirewall = false;
    };

    systemd.services = {
      # The module's tmpfiles rule for mediaLocation is type "e". That adjusts
      # an existing directory and leaves a non-default path for us to create.
      # The immich user and group come from the module.
      # https://github.com/NixOS/nixpkgs/issues/491953
      immich-media-directory = {
        description = "Create the Immich library on the vault disk";
        after = [ "vault.mount" ];
        bindsTo = [ "vault.mount" ];
        before = [ "immich-server.service" ];
        # Requires from immich-server, so a failed create keeps the server down.
        requiredBy = [ "immich-server.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          install -d -m 0700 -o immich -g immich /vault/immich
        '';
      };

      # List options merge with the module, so postgresql.target stays in
      # `after` and this unit is appended.
      immich-server = {
        after = [ "immich-media-directory.service" ];
        wants = [ "immich-media-directory.service" ];
      };
    };

    networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
      2283 # Immich
    ];
  };
}
