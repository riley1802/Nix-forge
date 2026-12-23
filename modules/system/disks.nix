# Extra disks: the vault SSD, the data disk, and the USB game drive.
{ config, lib, ... }:
let
  cfg = config.my.system.disks;
in
{
  options.my.system.disks.enable = lib.mkEnableOption "vault disk, data disk, and game drive";

  config = lib.mkIf cfg.enable {
    fileSystems = {
      # The disk labeled "vault". Existing backups stay where they are.
      # The arr files live on the 4 TB game drive. /vault/media is only the
      # view the apps already use, so their saved paths do not change.
      "/vault" = {
        device = "/dev/disk/by-uuid/f279aaed-ae58-47e8-9629-d6654c68a0e9";
        fsType = "ext4";
      };

      # Samsung 256 GB NVMe. Free: Cassini's folders were deleted (docs/guides/cassini-removed.md).
      "/data" = {
        device = "/dev/disk/by-uuid/b4205a07-a02d-4812-90bc-827d72a56683";
        fsType = "ext4";
      };

      # NTFS, so the existing "old stuff" directory is not rewritten or
      # repartitioned. The kernel ntfs3 driver left that directory open to
      # other users. ntfs-3g with a uid and dmask shows the whole volume
      # as rileyt-only, and silent ignores chmod on a filesystem that has
      # one mode for every file.
      # https://wiki.nixos.org/wiki/NTFS
      # https://man.archlinux.org/man/ntfs-3g.8.en
      "/mnt/game-drive" = {
        device = "/dev/disk/by-uuid/1882D08A82D06DAE";
        fsType = "ntfs-3g";
        noCheck = true;
        options = [
          "nosuid"
          "nodev"
          # ntfs-3g needs numeric ids for file ownership: the login user's
          # uid (pinned in modules/system/users.nix) and the "users" group.
          "uid=${toString config.users.users.${config.my.user}.uid}"
          "gid=${toString config.ids.gids.users}"
          "dmask=077"
          "fmask=177"
          "no_def_opts"
          "allow_other"
          "big_writes"
          "silent"
          # USB hard disk. After a shutdown it has to spin up and enumerate.
          # nofail still lets the desktop boot if the cable is unplugged.
          # The timeout is a maximum, not a delay: once the disk is there,
          # the mount proceeds. 15s was short enough that a cold start
          # skipped the mount, and every media service bound to it stayed down.
          "nofail"
          "x-systemd.device-timeout=2min"
          "x-systemd.mount-timeout=3min"
        ];
      };
    };

    # ntfs-3g for the game drive above.
    boot.supportedFilesystems = [ "ntfs" ];

    # This Seagate enclosure autosuspends. A sleeping disk misses the boot
    # mount and can stall the unmount during shutdown.
    # https://docs.kernel.org/driver-api/usb/power-management.html
    services.udev.extraRules = ''
      ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="0bc2", ATTR{idProduct}=="ab08", TEST=="power/control", ATTR{power/control}="on"
    '';

    systemd.services.systemd-tmpfiles-setup.after = [ "vault.mount" ];
    systemd.services.systemd-tmpfiles-resetup.after = [ "vault.mount" ];
  };
}
