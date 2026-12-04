# Login account for this computer.
{ config, lib, ... }:
{
  users.users.${config.my.user} = {
    isNormalUser = true;
    # Pinned to the uid NixOS gave this account, so the game drive's mount
    # (modules/hardware/disks.nix) can use it instead of a typed number.
    uid = 1000;
    description = "riley thomason";
    extraGroups =
      lib.optionals config.my.services.podman.enable [ "podman" ]
      ++ lib.optionals config.my.services.arr.media.enable [ "media" ]
      ++ [
        "networkmanager"
        "wheel"
      ];
  };
}
