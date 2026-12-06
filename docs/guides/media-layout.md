# Media layout

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/arr/media.nix` (disk mounts in `modules/hardware/disks.nix`) · **Last checked:** 2026-12-06

This is the shared storage under the whole media stack: where downloads and the library live, how the USB game drive is shared with the apps, and how a request travels from Seerr to Jellyfin. Every other media guide depends on it.

## At a glance
| | |
|---|---|
| Address | none (storage and background units) |
| Local port | none |
| Units | `vault-media.service` (the shared view), `media-directories.service` (creates folders), `media-stack-boot.timer` + `.service` (late-drive retry), `mnt-game\x2ddrive.mount`, `vault.mount` |
| Config | `modules/services/arr/media.nix`, `modules/hardware/disks.nix` |
| Data | `/vault/media` (view of `/mnt/game-drive/media`) |
| Secrets | none |

## How it's set up

Source files: `modules/services/arr/media.nix`, `modules/hardware/disks.nix`, `modules/core/users.nix`, `README.md` ("Media stack"), `lessons.md` ("Disks and storage", "Media stack and PIA"), `nix-agent.md`.

**The disks**

- `/mnt/game-drive`: the 4 TB USB game drive, NTFS, mounted with `ntfs-3g`. The whole volume looks owned by `rileyt` with private permissions, so the apps cannot see `old stuff` on it. `nofail` lets the desktop boot without it; the mount waits up to 2 minutes for the disk to appear. The systemd name for this mount is `mnt-game\x2ddrive.mount` (the hyphen is escaped).
- `/vault`: the ext4 "vault" disk. `/vault/media` on it is only an empty mountpoint (owned by root, mode 0755).

**The shared view (`vault-media.service`)**

- `bindfs` shows `/mnt/game-drive/media` at `/vault/media`. Everything there appears as group `media`, mode 0770, and new files are created as user `rileyt`, group `media`. Permission changes by apps are ignored (NTFS cannot store them anyway).
- It is tied to both mounts: if the game drive or `/vault` goes away, the view stops.
- Members of group `media`: Sonarr, Radarr, Lidarr, Bazarr, Jellyfin, qBittorrent, Cleanuparr, the AV1 trial user, and `rileyt` (so you can browse it without sudo).

**The folders (`media-directories.service`)**

Created after the view is up, owned by `root:media`, mode 0775:

| Folder | What goes there |
|---|---|
| `/vault/media/downloads/incomplete` | qBittorrent's unfinished downloads |
| `/vault/media/downloads/tv` | finished TV downloads (category `tv-sonarr`) |
| `/vault/media/downloads/movies` | finished movie downloads (category `radarr`) |
| `/vault/media/downloads/music` | finished music downloads (category `lidarr`) |
| `/vault/media/library/tv` | Sonarr's library, shown by Jellyfin |
| `/vault/media/library/movies` | Radarr's library, shown by Jellyfin; the AV1 trial copy goes here too |
| `/vault/media/library/music` | Lidarr's library, shown by Jellyfin, copied nightly to Google Drive |

The category-to-folder match is from `README.md`; the actual save path for each category is set inside qBittorrent and the apps.

**Who waits for what**

- qBittorrent, Sonarr, Radarr, Lidarr, Jellyfin and Bazarr (when on) want, start after and are bound to `media-directories.service`. Cleanuparr and the AV1 trial do the same in their own modules. Bound means: if the folders go away, these services stop too.
- `media-stack-boot.timer` covers a slow drive at boot: 30 s after boot, and 30 s after each failed try, it starts the game-drive mount, `vault-media`, `media-directories`, then any of qbittorrent, sonarr, radarr, lidarr, bazarr, jellyfin and cleanuparr that are enabled but not running. Once that succeeds the timer stops. After 6 tries it gives up and logs `game drive is still not mounted; media services stay down`. The try counter is `/run/media-stack-boot.attempts` (cleared at reboot).
- Prowlarr and Seerr do not use the drive and are not tied to it.

**How the apps hand files to each other**

1. Seerr sends a show request to Sonarr or a movie to Radarr. Music is added straight in Lidarr.
2. The app asks Prowlarr for a torrent. Prowlarr searches through the VPN.
3. The app sends the torrent to qBittorrent at `127.0.0.1:8080` with its category.
4. qBittorrent downloads through the VPN into `downloads/incomplete`, then the category folder under `downloads/`.
5. The app imports the finished file into `library/tv`, `library/movies` or `library/music`. `lessons.md` (Oct 31) records that Sonarr and Radarr hardlink (one file, two names, so it does not use double space); whether that still holds on the NTFS game drive is not confirmed from the config. The check below shows it.
6. Jellyfin shows the new item; Bazarr adds subtitles; the app posts to ntfy.
7. Cleanuparr removes stalled or failed downloads from the queue. `lidarr-drive` copies new music to Google Drive at 3:00 AM.

See [Seerr](seerr.md), [Sonarr](sonarr.md), [Radarr](radarr.md), [Lidarr](lidarr.md), [Prowlarr](prowlarr.md), [qBittorrent](qbittorrent.md), [Jellyfin](jellyfin.md), [Bazarr](bazarr.md), [Cleanuparr](cleanuparr.md), [PIA VPN](pia-vpn.md).

## Hook it up

- A new media app must run as group `media`, use `UMask=0002`, and be added to the bound list near the end of `media.nix` (and to the `media-stack-boot` loop if it should start late). Otherwise it cannot write here or starts before the drive.
- Use the `/vault/media/...` paths in every app, never `/mnt/game-drive/...`; the apps cannot read the raw mount.

## Use it

1. **Browse the library.** Why: quick look without opening an app. Check: the three folders list.

```sh
ls /vault/media/library
```

2. **See free space.** Why: a full drive stops downloads and imports.

```sh
df -h /vault/media
```

3. **Check a file's link count.** A number above 1 means the download and library copies share the same data (hardlink).

```sh
find /vault/media/library -type f -size +100M -printf '%n %p\n' -quit
```

## Start, stop, restart

Each asks for your password. Stopping the view stops every media app bound to it.

```sh
sudo systemctl restart vault-media.service
```

That restarts the view; the bound apps stop with it. Start them again in one go:

```sh
sudo systemctl start media-stack-boot.service
```

If `media-stack-boot` already ran this boot, it is still marked done; restart it instead:

```sh
sudo systemctl restart media-stack-boot.service
```

Check:

```sh
systemctl is-active vault-media.service media-directories.service
```

## Health and logs

```sh
findmnt /mnt/game-drive
```

```sh
findmnt /vault/media
```

Both must print a line. `/vault/media` shows a `fuse` type (that is bindfs).

```sh
systemctl status 'mnt-game\x2ddrive.mount' --no-pager
```

```sh
systemctl status vault-media.service --no-pager
```

```sh
ls -ld /vault/media/downloads /vault/media/downloads/tv /vault/media/library/tv
```

Each should show group `media` and `rwx` for owner and group.

```sh
journalctl -u media-stack-boot.service -b --no-pager
```

```sh
systemctl list-timers media-stack-boot.timer --no-pager
```

```sh
nixctl logs vault-media
```

## Turn it on or off for good

The line is `my.services.arr.media.enable = true;` in `hosts/nixos/default.nix`. It needs `hardware/disks`. Sonarr, Radarr, Lidarr, Bazarr, Jellyfin, qBittorrent, Cleanuparr, lidarr-drive and the AV1 trial all require it, so turn those off first or the build check fails.

1. Go to the repo on staging. Check: `git status` says `On branch staging`.

```sh
cd /etc/nixos
```

```sh
git switch staging
```

```sh
git pull
```

2. Flip it, then let nixctl check for broken dependencies. Check: `nixctl check` ends with `RESULT: OK`.

```sh
nixctl disable services/arr/media
```

```sh
nixctl check
```

3. Commit and push.

```sh
git commit -am "disable media layout"
```

```sh
git push
```

4. Check:

```sh
gh run list --workflow check.yml --limit 3
```

## Change its settings

- **New folder:** add it to the `install -d` list in `media-directories` in `media.nix`.
- **Permissions of the view:** the `bindfs` options in `vault-media`. Keep `force-group=media`; `mirror-only=@media` broke Sonarr and Lidarr before (`lessons.md`, Nov 4).
- **How long to wait for the drive:** `x-systemd.device-timeout` and `x-systemd.mount-timeout` in `modules/hardware/disks.nix`; the retry count (6) and interval (30 s) in `media-stack-boot` in `media.nix`.

Commit and push on `staging`.

## Troubleshooting

| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Every media app is down after boot | Game drive not mounted (slow spin-up, cable) | `findmnt /mnt/game-drive` and `journalctl -u media-stack-boot.service -b --no-pager` | Plug in or power the drive, then `sudo systemctl restart media-stack-boot.service` |
| `/vault/media` is empty | The view is not mounted; you see the bare mountpoint | `findmnt /vault/media` | `sudo systemctl restart vault-media.service`, then the boot helper |
| An app says a folder is invisible or "permission denied" | View permissions or group wrong | `ls -ld /vault/media/downloads/tv` | Check the `bindfs` line still has `force-group=media` |
| Disk looks full but files are small | `/vault` itself full, or the game drive | `df -h /vault /vault/media` | Free space on the drive that is full (root's 5% reserve on `/vault` is not usable by the apps, `lessons.md`) |
| Desktop stutters while Jellyfin transcodes | USB bus saturated by the game drive (`nix-agent.md`) | none | Prefer direct play |
| `nixos-rebuild`/switch error about the NTFS drive | ntfs-3g cannot remount an active volume; not a failed build (`nix-agent.md`) | `systemctl is-active vault-media.service` | Nothing; the mount keeps running |

## Remove it

Removing this module means removing the whole media stack first: every app guide linked above, plus `lidarr-drive` and the AV1 trial. Then delete `media.nix`, its line in `hosts/nixos/default.nix`, and the `media` group line in `modules/core/users.nix`; run `nixctl check`, commit and push. Nothing on the game drive is deleted: all media stays in `/mnt/game-drive/media`. Turning the module back on recreates the view and the folders over the same files.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
