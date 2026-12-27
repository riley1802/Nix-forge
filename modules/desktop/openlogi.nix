# MX Master 4: programs.openlogi (app, udev rules); boot loads uinput for seat ACL on /dev/uinput.
# https://openlogi.org/docs/installation
{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
let
  cfg = config.my.desktop.openlogi;
  upstream = inputs.openlogi.packages.${pkgs.stdenv.hostPlatform.system}.openlogi;
in
{
  # NixOS 26.11 has its own programs.openlogi with the same option names, and
  # two modules can't both declare them. The flake's module stays: it also
  # starts the agent at login, which the NixOS one doesn't.
  # https://github.com/NixOS/nixpkgs/blob/nixos-26.11/nixos/modules/programs/openlogi.nix
  disabledModules = [ "programs/openlogi.nix" ];

  options.my.desktop.openlogi.enable = lib.mkEnableOption "OpenLogi for the MX Master 4";

  config = lib.mkIf cfg.enable {
    # OpenLogi's udev rule tags /dev/uinput for the seat user. That node is a
    # static device until the module is loaded, so the ACL is never applied
    # unless uinput is loaded at boot.
    boot.kernelModules = [ "uinput" ];

    programs.openlogi = {
      enable = true;
      launchAtLogin = true;
      # Upstream's package (pinned rev and 0.9.0 alike) adds the libraries
      # GPUI loads at run time (libGL, wayland, vulkan-loader) to
      # openlogi-desktop only. The agent also keeps openlogi-overlay (the
      # Actions Ring) running, and that is a GPUI program too: without them
      # it panics with NoWaylandLib and the agent starts it again about once a
      # minute. This gives the overlay the same libraries.
      package = upstream.overrideAttrs (old: {
        postFixup = (old.postFixup or "") + ''
          patchelf --add-rpath "${
            lib.makeLibraryPath [
              pkgs.libGL
              pkgs.wayland
              pkgs.vulkan-loader
            ]
          }" "$out/bin/openlogi-overlay"
        '';
      });
    };
  };
}
