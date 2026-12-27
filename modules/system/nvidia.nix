# NVIDIA driver, held at 595.71.05 (see package below).
{ config, lib, ... }:
let
  cfg = config.my.system.nvidia;
in
{
  options.my.system.nvidia.enable = lib.mkEnableOption "NVIDIA driver";

  config = lib.mkIf cfg.enable {
    hardware = {
      enableRedistributableFirmware = true;
      graphics.enable = true;
      nvidia = {
        open = false;
        modesetting.enable = true;
        # Off on purpose (Riley, Dec 4 2026): it only saves GPU memory across
        # suspend and hibernate, and nothing in this config sets up sleep.
        powerManagement.enable = false;
        # VA-API on the NVIDIA cards (adds nvidia-vaapi-driver), so browsers
        # and players can decode video there. Jellyfin pins its own driver to
        # the iGPU (LIBVA_DRIVER_NAME=iHD in arr/jellyfin.nix), so it is not
        # affected. Riley's pick, Dec 4 2026.
        videoAcceleration = true;
        # 595.71.05 is what NixOS 26.05 shipped and what ran here before the
        # move to 26.11 (Dec 27 2026). 26.11's stable is 620.73.04, and with
        # 620.7x people report KDE on Wayland freezing at login when two or
        # more monitors are connected, on RTX 30 cards too. Go back to
        # nvidiaPackages.stable once a fixed driver is in nixos-26.11.
        # https://forums.developer.nvidia.com/t/620-release-feedback-discussion/388030?page=3
        # https://github.com/linuxmint/wayland/issues/264
        # Version and hashes: NixOS 26.05's nvidia-x11/default.nix.
        package = config.boot.kernelPackages.nvidiaPackages.mkDriver {
          version = "595.71.05";
          sha256_64bit = "sha256-NiA7iWC35JyKQva6H1hjzeNKBek9KyS3mK8G3YRva4I=";
          sha256_aarch64 = "sha256-XzKloS00dFKTd4ATWkTIhm9eG/OzR/Sim6MboNZWPu8=";
          openSha256 = "sha256-Lfz71QWKM6x/jD2B22SWpUi7/og30HRlXg1kL3EWzEw=";
          settingsSha256 = "sha256-mXnf3jyvznfB3OfKd657rxv0rYHQb/dX/Riw/+N9EKU=";
          persistencedSha256 = "sha256-Z/6IvEEa/XfZ5F5qoSIPvXJLGtscYVqjFxHZaN/M2Ts=";
        };
      };
    };
  };
}
