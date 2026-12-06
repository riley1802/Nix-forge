# Radarr

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/arr/radarr.nix` · **Last checked:** 2026-12-06

Radarr runs the movie library: it tracks the movies Riley wants, asks Prowlarr for torrents, sends them to qBittorrent, and moves finished movies into the movie library for Jellyfin.

## At a glance
| | |
|---|---|
| Address | http://nixos.taile9f484.ts.net:7878 (tailnet only) |
| Local port | 127.0.0.1:7878 |
| Unit | `radarr.service` |
| Config | `config.xml` somewhere under `/var/lib/radarr` (exact subfolder not written in the repo) |
| Data | `/var/lib/radarr`; movie files in `/vault/media/library/movies` |
| Secrets | none in the repo; Radarr's API key is in its `config.xml` |

## How it's set up

Source files: `modules/services/arr/radarr.nix`, `modules/core/overlays.nix`, `modules/services/arr/media.nix`, `modules/network/pia.nix`, `modules/infra/backup.nix`, `README.md` ("Media stack", "ntfy"), `lessons.md`.

- Stock NixOS `services.radarr` module, group `media`.
- The package comes from the nixpkgs-unstable pin (`modules/core/overlays.nix`). `pia.nix` notes it is Radarr 6, which takes commands on `/api/v3`.
- `bindaddress = "*"`; the firewall opens 7878 only on `tailscale0`.
- `UMask=0002` so new movie files stay writable for the `media` group. Unlike Sonarr, there is no extra start script that locks down Radarr's config folder.
- Needs `services/arr/media` (build check) and stops if the game drive goes away. See [Media layout](media-layout.md).
- Not on the VPN itself; searches go through [Prowlarr](prowlarr.md) and downloads through [qBittorrent](qbittorrent.md), both on the tunnel.
- `pia-health` ([PIA VPN](pia-vpn.md)) can stop and start Radarr after the VPN recovers and then triggers an RSS sync.
- The nightly backup (`modules/infra/backup.nix`, currently off) lists `/var/lib/radarr`.

Menu names inside Radarr come from the app, not from this repo.

## Hook it up

Set inside Radarr and stored in its database:

- **Download client:** qBittorrent at `127.0.0.1`, port `8080`, category `radarr` (the name the queue helper in `qbittorrent.nix` looks for). Check: Settings > Download Clients test passes.
- **Indexers:** pushed in by Prowlarr. Check: Settings > Indexers lists them.
- **Root folder:** `/vault/media/library/movies`. Check: Settings > Media Management shows it with free space.
- **Seerr** sends movie requests here ([Seerr](seerr.md)). **Bazarr** reads Radarr's library ([Bazarr](bazarr.md)). **Cleanuparr** reads its queue ([Cleanuparr](cleanuparr.md)).
- **Phone notifications:** ntfy connection under Settings > Connect, topic `movies`, user `apps`, on import only (`README.md`, "ntfy").
- **Uptime Kuma** checks Radarr every 60 seconds.

## Use it

1. **Open it.** `http://127.0.0.1:7878` on the desktop. Check: the movie list loads.
2. **Add a movie.** Add New, search, root folder `/vault/media/library/movies`, pick a quality profile, add with search. Check: Activity > Queue shows it downloading.
3. **Watch the import.** When qBittorrent finishes, Radarr moves it into a `Title (Year)` folder under `/vault/media/library/movies`. Check: the movie shows as downloaded and a `movies` notification arrives.
4. **Fix a stuck grab.** Activity > Queue, remove with blocklist, search again. Cleanuparr does this after 3 strikes when its cleaner is on.

## Start, stop, restart

Each asks for your password.

```sh
sudo systemctl restart radarr.service
```

```sh
sudo systemctl stop radarr.service
```

```sh
sudo systemctl start radarr.service
```

Check:

```sh
systemctl is-active radarr.service
```

## Health and logs

```sh
systemctl status radarr.service --no-pager
```

```sh
curl -s http://127.0.0.1:7878/ping
```

An OK answer means Radarr is up.

```sh
nixctl logs radarr
```

Radarr's System > Status page lists its own health warnings.

## Turn it on or off for good

The line is `my.services.arr.radarr.enable = true;` in `hosts/nixos/default.nix`.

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

2. Flip it. Check: `git diff` shows one line.

```sh
nixctl disable services/arr/radarr
```

3. Commit and push; Comin switches within about 60 seconds of `main` moving.

```sh
git commit -am "disable radarr"
```

```sh
git push
```

4. Check:

```sh
gh run list --workflow check.yml --limit 3
```

Then `systemctl is-active radarr.service`.

## Change its settings

- **In Radarr:** profiles, root folder, download client, connections. Saved in its database.
- **Updates:** from the nixpkgs-unstable pin via `nixctl update`; no in-app updates.
- **Port, bind address, umask:** `modules/services/arr/radarr.nix`, then commit and push on `staging`.

## Troubleshooting

| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Page down | Service stopped or drive missing | `systemctl is-active radarr.service` and `findmnt /vault/media` | Fix the drive ([Media layout](media-layout.md)), then `sudo systemctl start radarr.service` |
| Chrome will not open the `ts.net` address | Chrome upgrades `http://*.ts.net` to HTTPS | `curl -s http://127.0.0.1:7878/ping` | Use the tailnet IP (`tailscale ip -4`) with `:7878` |
| Cannot see `downloads/movies` | Group or permissions wrong on the media view | `ls -ld /vault/media/downloads/movies` shows group `media` | See [Media layout](media-layout.md) |
| Download client unavailable | qBittorrent down | `systemctl is-active qbittorrent.service` | See [qBittorrent](qbittorrent.md) |
| All indexers unavailable | VPN down | `systemctl status pia-health.service --no-pager` | See [PIA VPN](pia-vpn.md) |
| Movies wait behind music in qBittorrent | Should not happen: a timer moves `radarr` torrents ahead of `lidarr` each minute | `journalctl -u qbittorrent-prefer-video.service -n 5 --no-pager` | See [qBittorrent](qbittorrent.md) |

## Remove it

1. Turn it off as above.
2. To delete the code: remove `modules/services/arr/radarr.nix`, its line in `hosts/nixos/default.nix`, `"radarr"` in the list near the end of `media.nix` and in the `media-stack-boot` loop, and the `radarr` lines in `pia-health` in `pia.nix`. Run `nixctl check`, then commit and push.
3. What stays: `/var/lib/radarr` and every movie in `/vault/media/library/movies`. The AV1 trial reads that same folder.
4. To get it back: turn it on again; it reuses `/var/lib/radarr`.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
