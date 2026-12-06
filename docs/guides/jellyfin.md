# Jellyfin

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/arr/jellyfin.nix` · **Last checked:** 2026-12-06

Jellyfin is the home media server: it plays the TV shows, movies and music that Sonarr, Radarr and Lidarr put in the library. Riley watches and listens through it on the desktop, the phone, Minty and anything on the home Wi-Fi.

## At a glance
| | |
|---|---|
| Address | http://nixos.taile9f484.ts.net:8096 (tailnet), http://192.168.50.101:8096 (home Wi-Fi) |
| Local port | 127.0.0.1:8096 |
| Unit | `jellyfin.service` |
| Config | `/var/lib/jellyfin/config` (hardware settings in `/var/lib/jellyfin/config/encoding.xml`) |
| Data | `/var/lib/jellyfin` (its database and settings); media in `/vault/media/library/{tv,movies,music}` |
| Secrets | none in the repo; the admin login lives in Jellyfin's own database |

## How it's set up

Source files: `modules/services/arr/jellyfin.nix`, `modules/services/arr/media.nix`, `hosts/nixos/default.nix`, `README.md` ("System configuration" and "Media stack"), `modules/infra/backup.nix`.

- The stock NixOS `services.jellyfin` module runs it, as user `jellyfin` in group `media`, so it can read the library on the game drive. The user is also in the `render` and `video` groups so it can use the graphics chip.
- Firewall: TCP 8096 is open on `tailscale0` (the tailnet) and on `enp132s0` (the home network) on purpose, so phones and TVs on the home Wi-Fi can play. It is not open on the VPN interface. There is no Tailscale Serve (HTTPS) route for Jellyfin.
- Video conversion (transcoding) uses the Intel iGPU through QuickSync, never the NVIDIA card. Every time the service starts, a script rewrites `encoding.xml` to set: hardware acceleration `qsv`, device `/dev/dri/by-path/pci-0000:00:02.0-render` for both QuickSync and VA-API, hardware encoding on, AV1 encoding allowed, and hardware decoding for h264, hevc, vp9 and av1. It logs one line starting `jellyfin encoding:` when it does this.
- `UMask=0002` so files Jellyfin writes stay writable for the `media` group.
- `TimeoutStopSec=2min`: Jellyfin gets two minutes to shut down. The library database is on the USB drive, and killing it early left a broken library before.
- It starts only after the media folders exist (`media-directories.service`, see [Media layout](media-layout.md)) and stops if the game drive goes away. `media-stack-boot.timer` starts it later if the drive was slow to show up at boot.
- The nightly backup (`modules/infra/backup.nix`, currently off) lists `/var/lib/jellyfin`.

Menu names inside Jellyfin's own pages (Dashboard, Libraries and so on) come from the app, not from this repo.

## Hook it up

- **Library folders.** The apps that fill the library write to `/vault/media/library/tv`, `/vault/media/library/movies` and `/vault/media/library/music`. Which folder each Jellyfin library points at is stored in Jellyfin's database, not in the repo. Check in Jellyfin under Dashboard > Libraries.
- **Phone, Minty, TV.** Install the Jellyfin app and enter a server address:
  - On the tailnet: `http://nixos.taile9f484.ts.net:8096`.
  - On the home Wi-Fi without Tailscale: `http://192.168.50.101:8096`.
  - Check: the app shows the login screen for this server.
- **Seerr** talks to Jellyfin to know what is already in the library. Its Jellyfin setting must have an empty URL base (`lessons.md`, Oct 28). See [Seerr](seerr.md).
- **Uptime Kuma** checks Jellyfin every 60 seconds (`README.md`, "Media stack").

## Use it

1. **Open it.** On the desktop go to `http://127.0.0.1:8096` in a browser. Why: loopback always works, even with Tailscale down. Check: the Jellyfin login page loads.
2. **Pick up new files.** New downloads normally appear on their own. If something is missing, go to Dashboard > Libraries and scan the library. Check: the item shows on the home page.
3. **See how a device is being served.** The main Dashboard page lists active devices and whether each is direct playing or transcoding; the info icon gives the reason. Why: transcoding is what loads the iGPU and the USB drive. Check: your device appears in the list while it plays.

## Start, stop, restart

Each of these asks for your password (you are in the `wheel` group).

```sh
sudo systemctl restart jellyfin.service
```

```sh
sudo systemctl stop jellyfin.service
```

```sh
sudo systemctl start jellyfin.service
```

Check after any of them:

```sh
systemctl is-active jellyfin.service
```

It prints `active` when running. A stop can take up to two minutes; that is the `TimeoutStopSec` above doing its job.

## Health and logs

```sh
systemctl status jellyfin.service --no-pager
```

```sh
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8096/
```

A number in the 200 or 300 range means the web page answers.

```sh
nixctl logs jellyfin
```

```sh
journalctl -u jellyfin.service -b --no-pager | grep 'jellyfin encoding'
```

That last line proves the iGPU settings were written at the last start.

```sh
ls -l /dev/dri/by-path/pci-0000:00:02.0-render
```

That is the Intel render node Jellyfin transcodes on. If it is missing, transcoding falls back or fails.

Jellyfin also writes its own log files, including one per transcode (`FFmpeg.*.log`), in its log directory. The path is the NixOS module's default and is not written in this repo; it shows in the start command (look for `--logdir`):

```sh
systemctl show -p ExecStart jellyfin.service --no-pager
```

## Turn it on or off for good

The on/off line is `my.services.arr.jellyfin.enable = true;` in `hosts/nixos/default.nix`. The AV1 trial needs Jellyfin; turn `services/arr/av1-trial` off first if you turn Jellyfin off.

1. Go to the repo on the staging branch. Why: changes deploy from `staging` through GitHub. Check: `git status` says `On branch staging`.

```sh
cd /etc/nixos
```

```sh
git switch staging
```

```sh
git pull
```

2. Flip the line. `disable` deletes the line, `enable` adds it back. Check: `git diff` shows only that line.

```sh
nixctl disable services/arr/jellyfin
```

3. Commit and push. Why: `check.yml` builds it on the runner `nixos`, `promote` moves `main`, and Comin switches the desktop within about 60 seconds.

```sh
git commit -am "disable jellyfin"
```

```sh
git push
```

4. Check the deploy.

```sh
gh run list --workflow check.yml --limit 3
```

After it is green and a minute has passed, `systemctl is-active jellyfin.service` prints `inactive` (off) or `active` (on).

## Change its settings

- **In Jellyfin's dashboard:** users, libraries, playback and most other settings. They are saved in `/var/lib/jellyfin` and survive restarts.
- **Exception, hardware transcoding:** the hardware acceleration type, the QuickSync and VA-API device, hardware encoding, AV1 encoding and the hardware decoding codecs are reset by the start script on every start. Change those in `modules/services/arr/jellyfin.nix` (the `set_text`, `set_bool` and `required_codecs` lines), not in the dashboard.
- **Firewall or groups:** edit `jellyfin.nix`, then commit and push on `staging` as above.

## Troubleshooting

| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Page does not load anywhere | Service down, often because the game drive is not mounted | `systemctl is-active jellyfin.service` and `findmnt /vault/media` | Plug in or wake the drive; see [Media layout](media-layout.md). Then `sudo systemctl start jellyfin.service` |
| Loads on the desktop, not in Chrome at `http://nixos.taile9f484.ts.net:8096` | Chrome upgrades every `http://*.ts.net` address to HTTPS (`lessons.md`), and port 8096 has no certificate | open `http://127.0.0.1:8096` on the desktop | In Chrome use the desktop's tailnet IP instead (`tailscale ip -4` shows it), or use the Jellyfin app |
| Not reachable on the home Wi-Fi | Wrong address or the device is not on the home network | `ss -ltn 'sport = :8096'` shows it listening | Use `http://192.168.50.101:8096` |
| Playback stutters while transcoding | iGPU not used, or the USB drive is saturated | `journalctl -u jellyfin.service -b --no-pager \| grep 'jellyfin encoding'` and the render node check above | If the line is missing, restart Jellyfin. Disk stalls under transcode are a known issue (`nix-agent.md`); prefer direct play |
| Dashboard hardware setting "won't stick" | The start script rewrites it | the `jellyfin encoding` log line | Change it in `jellyfin.nix` instead |
| Library broken after a hard power-off | Database half written | `nixctl logs jellyfin` | Restore `/var/lib/jellyfin` from a backup if the backup is on; otherwise rescan |

## Remove it

1. Turn it off as in "Turn it on or off for good" (and the AV1 trial first).
2. To delete the code too, remove `modules/services/arr/jellyfin.nix`, its line in `hosts/nixos/default.nix`, and the `jellyfin` name in the list near the end of `modules/services/arr/media.nix` and in the start loop of `media-stack-boot`. Run `nixctl check` (it builds nothing and reports config errors), then commit and push on `staging`.
3. What stays: `/var/lib/jellyfin` (watch history, users, settings) and every media file in `/vault/media/library`. Nothing in the library is deleted.
4. To get it back: turn the module on again. It reuses `/var/lib/jellyfin` as it was.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
