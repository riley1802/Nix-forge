# Disks and mounts

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/hardware/disks.nix` · **Last checked:** 2026-12-06

This module mounts the desktop's three extra disks: the vault SSD at `/vault`, the Samsung NVMe at `/data`, and the 4 TB USB game drive at `/mnt/game-drive`. The media apps and Immich live on these.

## At a glance
| | |
|---|---|
| Address | none (filesystems) |
| Local port | none |
| Unit | `vault.mount`, `data.mount`, `mnt-game\x2ddrive.mount`; media view `vault-media.service`, `media-directories.service`, retry timer `media-stack-boot.timer` |
| Config | `modules/hardware/disks.nix`; root, `/boot` and swap in `hosts/nixos/hardware-configuration.nix`; the media view in `modules/services/arr/media.nix` |
| Data | `/vault`, `/data`, `/mnt/game-drive`, `/vault/media` |
| Secrets | none |

## How it's set up
Source files: `modules/hardware/disks.nix`, `hosts/nixos/hardware-configuration.nix`, `modules/services/arr/media.nix`, `modules/core/users.nix`, `modules/infra/backup.nix`, `README.md`, `nix-agent.md`, `lessons.md`.

Every disk:

| Mount | Disk | Filesystem | Identified by | Holds |
|---|---|---|---|---|
| `/` | root NVMe | ext4 | UUID `04a6e43e-03ed-417e-822e-dfe2f6a54647` | the system, `/nix/store`, `/var/lib` (Prometheus, Loki, Postgres...), `/games/steam-library` |
| `/boot` | EFI partition | vfat | UUID `66F2-6531` | boot menu (systemd-boot) |
| swap | | swap | UUID `df1c31b5-ca63-4f39-8e52-b4f7c84cb712` | swap |
| `/vault` | SSD labeled "vault" | ext4 | UUID `f279aaed-ae58-47e8-9629-d6654c68a0e9` | `/vault/immich` (photos), older backups (`/vault/home-backup`), the `/vault/media` view |
| `/data` | Samsung 256 GB NVMe | ext4 | UUID `b4205a07-a02d-4812-90bc-827d72a56683` | Cassini's data: knowledge folder, search-index Postgres tablespace, cache, mail ([layout](cassini-data.md)); the old Obsidian notes were deleted on Dec 17 2026; `/data` itself is owned by rileyt |
| `/mnt/game-drive` | 4 TB Seagate USB hard disk | NTFS (ntfs-3g) | UUID `1882D08A82D06DAE` | the media files (`media/`) and the private "old stuff" folder |

Details:
- **Game drive mount options:** `nosuid`, `nodev`, owner `uid=1000` (rileyt, pinned in `modules/core/users.nix`), group `users`, `dmask=077`, `fmask=177`, so the whole volume looks rileyt-only and "old stuff" stays private. `silent` ignores chmod (NTFS has one mode for every file). `nofail` lets the desktop boot with the cable unplugged. `x-systemd.device-timeout=2min` and `x-systemd.mount-timeout=3min` give the USB disk time to spin up (15 s was too short).
- **No autosuspend:** a udev rule keeps the Seagate enclosure (USB id `0bc2:ab08`) powered, because a sleeping disk missed the boot mount and stalled shutdown.
- **`/vault/media`** is not a disk (more in [Media layout](media-layout.md)). It is a bindfs view (`vault-media.service`) of `/mnt/game-drive/media`, shown as group `media`, mode `0770`, so Sonarr, Radarr, Lidarr and the other media apps can read and write it. The apps keep their old `/vault/media/...` paths.
- **Retry:** if the game drive shows up late, `media-stack-boot.timer` (from 30 s after boot, every 30 s, at most 6 tries) mounts it and starts the view and the media apps.
- `systemd-tmpfiles` waits for `vault.mount`. `/vault` itself must stay owned by `root:root`, or tmpfiles refuses to make folders there ("unsafe path transition").
- The unit name for `/mnt/game-drive` escapes the hyphen: `mnt-game\x2ddrive.mount`. In a shell, wrap it in single quotes.
- The backup only starts once `/vault` is mounted ([Backup](backup.md)).

## Hook it up
- **A program that needs a disk:** order its unit after the mount (e.g. `after = [ "vault.mount" ]`) or use `RequiresMountsFor = [ "/vault" ]`, as the backup does. For the game drive use the escaped name.
- **Steam:** keep games on `/games/steam-library` (root disk). Do not put the Steam library on the NTFS game drive (README).
- **[Immich](immich.md):** stays on `/vault/immich` (ext4). Files copied onto NTFS do not show up in Immich (`lessons.md`).

## Use it
1. **See every disk and how full it is.**
```sh
df -h / /boot /vault /data /mnt/game-drive /vault/media
```
Check: each line shows a size; `/vault/media` shows the same size as `/mnt/game-drive`.
2. **See every disk the system knows, with labels and UUIDs.**
```sh
lsblk -f
```
3. **Is a mount up?**
```sh
findmnt /mnt/game-drive
```
```sh
findmnt /vault
```
Check: a line with the source device and `ntfs-3g`/`fuseblk` or `ext4`.
4. **Mount units at a glance.**
```sh
systemctl is-active vault.mount data.mount 'mnt-game\x2ddrive.mount' vault-media.service media-directories.service
```
5. **Swap.**
```sh
swapon --show
```

## Start, stop, restart
Each asks for your password. Stop the media apps before unmounting the game drive, or they lose their files mid-write.
```sh
sudo systemctl start 'mnt-game\x2ddrive.mount'
```
```sh
sudo systemctl start vault-media.service media-directories.service
```
```sh
sudo systemctl restart vault-media.service
```
Unmount the game drive safely (stops the view and the media apps bound to it first):
```sh
sudo systemctl stop 'mnt-game\x2ddrive.mount'
```
Check:
```sh
findmnt /mnt/game-drive
```
Prints nothing once it is unmounted.

## Health and logs
```sh
systemctl status 'mnt-game\x2ddrive.mount' --no-pager
```
```sh
systemctl status vault-media.service --no-pager
```
```sh
journalctl -u media-stack-boot.service -b --no-pager
```
```sh
journalctl -k -b --no-pager | grep -iE 'usb|sd[a-z]|ntfs' | tail -n 30
```
Reserved space on `/vault` (ext4 keeps 5% for root; asks for your password; replace the device with the one `findmnt /vault` shows):
```sh
sudo tune2fs -l /dev/disk/by-uuid/f279aaed-ae58-47e8-9629-d6654c68a0e9 | grep -i 'reserved block count'
```

## Turn it on or off for good
`my.hardware.disks.enable = true;` in `hosts/nixos/default.nix`. `services/arr/media` refuses to build without it, and the media stack and Immich need the mounts. Turning it off is not practical.

## Change its settings
In `modules/hardware/disks.nix`, commit, push `staging` ([GitOps and deploys](gitops-and-deploys.md)):
- **Add a disk:** find its UUID with `lsblk -f`, add a `fileSystems."/mountpoint"` block with `device = "/dev/disk/by-uuid/..."` and `fsType`. Add `nofail` for anything removable.
- **USB wait time:** `x-systemd.device-timeout` / `x-systemd.mount-timeout`.
- **A replaced disk:** new UUID in its `device` line. Root, `/boot` and swap UUIDs are in `hardware-configuration.nix`, which is regenerated with `nixos-generate-config`, not hand-edited.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Media apps all down after boot | Game drive came up late or cable out | `findmnt /mnt/game-drive` | Plug in, then `sudo systemctl start 'mnt-game\x2ddrive.mount'` and `sudo systemctl start media-stack-boot.service` |
| `/vault` shows 0 B free | ext4 full, last blocks are root's reserve (`lessons.md`) | `df -h /vault` | Free space; it is not an unmounted disk |
| Downloads + library look twice as big | Sonarr/Radarr hardlink: two paths, one file | none | Not a problem |
| `/vault/media` empty | bindfs view down | `systemctl is-active vault-media.service` | `sudo systemctl restart vault-media.service` |
| "unsafe path transition" in the journal | `/vault` owned by someone other than root | `stat -c '%U:%G' /vault` | `sudo chown root:root /vault` (leave `home-backup` alone) |
| A deploy reports an error reloading the game drive | ntfs-3g can't remount a live volume; the generation is fine (`lessons.md`) | `findmnt /mnt/game-drive` | Nothing to fix |
| A unit ordered on `mnt-game-drive.mount` never starts | Unescaped name | none | Use `mnt-game\x2ddrive.mount` |
| Shutdown hangs on the USB disk | Enclosure autosuspended | `cat /sys/bus/usb/devices/*/power/control` | The udev rule should set `on`; check the USB id still matches `0bc2:ab08` |

## Remove it
Disabling the module only stops mounting; nothing on any disk is deleted. The files stay on the disks and come back when the mounts return.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
