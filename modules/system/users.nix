# Login account for this computer.
{ config, lib, ... }:
{
  # pkexec is how root work runs on this machine. NixOS 26.11 stopped
  # installing it unless it is asked for, and Plasma doesn't ask.
  # https://github.com/NixOS/nixpkgs/blob/nixos-26.11/nixos/modules/security/polkit.nix
  security.polkit.enablePkexecWrapper = true;

  users.users.${config.my.user} = {
    isNormalUser = true;
    # Pinned to the uid NixOS gave this account, so the game drive's mount
    # (modules/system/disks.nix) can use it instead of a typed number.
    uid = 1000;
    description = "riley thomason";
    extraGroups =
      lib.optionals config.my.system.podman.enable [ "podman" ]
      ++ lib.optionals config.my.media.media.enable [ "media" ]
      ++ [
        "networkmanager"
        "wheel"
      ];
  };
}
