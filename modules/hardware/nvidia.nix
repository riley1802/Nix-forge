# NVIDIA driver. The desktop uses the stable package.
{ config, lib, ... }:
let
  cfg = config.my.hardware.nvidia;
in
{
  options.my.hardware.nvidia.enable = lib.mkEnableOption "NVIDIA driver";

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
        package = config.boot.kernelPackages.nvidiaPackages.stable;
      };
    };
  };
}
