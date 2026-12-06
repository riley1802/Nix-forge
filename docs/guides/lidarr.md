# Lidarr

**Device:** NixOS desktop (`nixos`) · **Modules:** `modules/services/arr/lidarr.nix`, `modules/services/arr/lidarr-drive.nix` · **Last checked:** 2026-12-06

Lidarr runs the music library: add an artist, and it finds albums through Prowlarr, downloads them with qBittorrent and files them in the music library. Every night at 3:00 AM a separate job (`lidarr-drive`) copies new music to Google Drive.

## At a glance
| | |
|---|---|
| Address | http://nixos.taile9f484.ts.net:8686 (tailnet only) |
| Local port | 127.0.0.1:8686 |
| Units | `lidarr.service`; `lidarr-drive.service` + `lidarr-drive.timer` (nightly copy) |
| Config | `config.xml` under `/var/lib/lidarr`; rclone config `/home/rileyt/.config/rclone/rclone.conf` |
| Data | `/var/lib/lidarr`; music in `/vault/media/library/music`; Drive copy in `gdrive:Lidarr` |
| Secrets | none in the repo; Lidarr's API key is in its `config.xml`; the Drive sign-in is in `rclone.conf` |

## How it's set up

Source files: `modules/services/arr/lidarr.nix`, `modules/services/arr/lidarr-drive.nix`, `packages/lidarr.nix`, `modules/services/arr/media.nix`, `modules/network/pia.nix`, `README.md` ("Media stack", "lidarr-drive", "ntfy", "Backups"), `lessons.md`, `nix-agent.md`.

**Lidarr**

- Stock NixOS `services.lidarr` module, group `media`, but the package is the official Lidarr 3.1.6.5079 Linux tarball built in `packages/lidarr.nix` (nixpkgs did not have the current release).
- `LIDARR__UPDATE__MECHANISM=external`: in-app updates are turned off, because they cannot replace the Nix store copy.
- `bindaddress = "*"`; the firewall opens 8686 only on `tailscale0`. `UMask=0002`.
- Needs `services/arr/media` and stops if the game drive goes away ([Media layout](media-layout.md)).
- Not on the VPN; searches go through [Prowlarr](prowlarr.md) and downloads through [qBittorrent](qbittorrent.md). `pia-health` can stop and start Lidarr after a VPN recovery and triggers an RSS sync on its `/api/v1` API.
- In qBittorrent, music torrents (category `lidarr`) are kept behind movies and shows by a once-a-minute helper.

**lidarr-drive (nightly Google Drive copy)**

- `lidarr-drive.timer` fires at 03:00 `America/Chicago` every night. `Persistent=true`: if the desktop was off at 3:00, it runs at the next boot.
- `lidarr-drive.service` runs as `rileyt`, group `media`, and does `rclone copy /vault/media/library/music gdrive:Lidarr` with `--ignore-existing` (files already on Drive are skipped, never re-uploaded), `--create-empty-src-dirs`, 4 transfers, stats every minute.
- It is `copy`, not `sync`: files removed from the library stay on Drive. Nothing on Drive is ever deleted by this job.
- Safety checks before it copies; any failure stops the run with a message: the rclone config file must exist, the source folder must exist and not be empty, and the source must really be on the `/vault/media` mount. If `/vault/media` is not mounted at all, the run is skipped, not failed.
- It uses the rclone remote `gdrive` from Riley's own rclone config, which Home Manager does not manage (`nix-agent.md`).
- The nightly restic backup leaves the music library out because this job already copies it.

Menu names inside Lidarr come from the app, not from this repo.

## Hook it up

Set inside Lidarr and stored in its database:

- **Download client:** qBittorrent at `127.0.0.1`, port `8080`, category `lidarr`. Check: Settings > Download Clients test passes.
- **Indexers:** pushed in by Prowlarr. Check: Settings > Indexers lists them.
- **Root folder:** `/vault/media/library/music`. Check: it shows with free space.
- **Phone notifications:** ntfy connection, topic `music`, user `apps`, on import (`README.md`, "ntfy").
- **Seerr does not request music.** Add artists here.
- **Jellyfin** shows the music from `/vault/media/library/music` ([Jellyfin](jellyfin.md)).
- **Google Drive:** the `gdrive` remote in `~/.config/rclone/rclone.conf`. Check:

```sh
rclone listremotes
```

It should list `gdrive:`.

## Use it

1. **Open Lidarr.** `http://127.0.0.1:8686`. Check: the artist list loads.
2. **Add an artist.** Add New, search, root folder `/vault/media/library/music`, pick profiles, add with search. Check: Activity > Queue shows albums downloading.
3. **After import** the album sits under the artist's folder in `/vault/media/library/music` and a `music` notification arrives.
4. **See what reached Drive.** Check the last copy's log:

```sh
journalctl -u lidarr-drive.service -n 30 --no-pager
```

5. **Run the Drive copy now** instead of waiting for 3:00 (asks for your password; it can take a long time on a big first run):

```sh
sudo systemctl start --no-block lidarr-drive.service
```

Check: `systemctl is-active lidarr-drive.service` says `activating` while it runs, then the journal shows rclone's transfer totals.

## Start, stop, restart

Each asks for your password.

```sh
sudo systemctl restart lidarr.service
```

```sh
sudo systemctl stop lidarr.service
```

```sh
sudo systemctl start lidarr.service
```

Stop a running Drive copy (it resumes next night; already-copied files are skipped):

```sh
sudo systemctl stop lidarr-drive.service
```

Check:

```sh
systemctl is-active lidarr.service
```

## Health and logs

```sh
systemctl status lidarr.service --no-pager
```

```sh
curl -s http://127.0.0.1:8686/ping
```

```sh
nixctl logs lidarr
```

```sh
systemctl list-timers lidarr-drive.timer --no-pager
```

That shows the next and last 3:00 run.

```sh
systemctl status lidarr-drive.service --no-pager
```

```sh
rclone lsf gdrive:Lidarr --max-depth 1
```

That lists the top folders on Drive (it reads Google Drive over the internet, changes nothing).

## Turn it on or off for good

Two separate lines in `hosts/nixos/default.nix`:

- `my.services.arr.lidarr.enable = true;` (Lidarr itself)
- `my.services.arr.lidarr-drive.enable = true;` (the nightly copy; it does not need Lidarr running, only the music folder)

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

2. Flip the one you want. Check: `git diff` shows one line.

```sh
nixctl disable services/arr/lidarr-drive
```

```sh
nixctl disable services/arr/lidarr
```

3. Commit and push; Comin switches within about 60 seconds of `main` moving.

```sh
git commit -am "disable lidarr-drive"
```

```sh
git push
```

4. Check:

```sh
gh run list --workflow check.yml --limit 3
```

Then `systemctl is-active lidarr.service` or `systemctl list-timers lidarr-drive.timer --no-pager` (gone when off).

## Change its settings

- **In Lidarr:** profiles, root folder, download client, connections; saved in its database.
- **Lidarr version:** change `version` (and the hash) in `packages/lidarr.nix`. Never use the in-app update.
- **Drive copy:** `lidarr-drive.nix` has two options you can set in `hosts/nixos/default.nix`:
  - `my.services.arr.lidarr-drive.source` (default `/vault/media/library/music`)
  - `my.services.arr.lidarr-drive.destination` (default `gdrive:Lidarr`; must be a folder, not the remote root)
- **Drive time:** `OnCalendar` in `lidarr-drive.nix`.
- **Drive sign-in:** rclone's own `rclone config` edits `~/.config/rclone/rclone.conf`; it is not managed by Nix.

Commit and push on `staging` after any `.nix` change.

## Troubleshooting

| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Page down | Service stopped or drive missing | `systemctl is-active lidarr.service` and `findmnt /vault/media` | [Media layout](media-layout.md), then `sudo systemctl start lidarr.service` |
| Chrome will not open the `ts.net` address | Chrome upgrades `http://*.ts.net` to HTTPS | `curl -s http://127.0.0.1:8686/ping` | Use the tailnet IP (`tailscale ip -4`) with `:8686` |
| "Connection refused" to 127.0.0.1:8080 | qBittorrent not running yet | `systemctl is-active qbittorrent.service` | See [qBittorrent](qbittorrent.md) |
| Albums sit queued for days | Stalled torrents fill the active slots | qBittorrent's list | Remove and blocklist stalled grabs in Activity > Queue; turn on Cleanuparr's stall rule ([Cleanuparr](cleanuparr.md)) |
| Lidarr offers an update | In-app updates are disabled on purpose | none | Update `packages/lidarr.nix` |
| Drive copy failed: `rclone config is missing` | `~/.config/rclone/rclone.conf` gone | `rclone listremotes` | Recreate the `gdrive` remote with `rclone config` |
| Drive copy failed: `source has no children` or `not on /vault/media` | Game drive missing or the view not mounted, so the folder is empty | `findmnt /vault/media` | Fix the mount ([Media layout](media-layout.md)); the job refuses on purpose |
| Drive copy failed with a Google error | The Drive sign-in expired | `journalctl -u lidarr-drive.service -n 30 --no-pager` | Reconnect the remote with `rclone config reconnect gdrive:` |

## Remove it

1. Turn off `lidarr-drive` and/or `lidarr` as above.
2. To delete the code: remove `lidarr.nix` (and `lidarr-drive.nix` if wanted), `packages/lidarr.nix`, their lines in `hosts/nixos/default.nix`, `"lidarr"` in the list near the end of `media.nix` and in the `media-stack-boot` loop, and the `lidarr` lines in `pia-health` in `pia.nix`. Run `nixctl check`, then commit and push.
3. What stays: `/var/lib/lidarr`, all music in `/vault/media/library/music`, and everything already in `gdrive:Lidarr` on Drive. `~/.config/rclone/rclone.conf` stays too.
4. To get it back: turn it on again; it reuses `/var/lib/lidarr`, and the Drive copy skips files already there.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
