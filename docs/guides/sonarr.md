# Sonarr

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/arr/sonarr.nix` · **Last checked:** 2026-12-06

Sonarr runs the TV library: it tracks the shows Riley wants, asks Prowlarr for torrents, sends them to qBittorrent, and moves finished episodes into the TV library for Jellyfin.

## At a glance
| | |
|---|---|
| Address | http://nixos.taile9f484.ts.net:8989 (tailnet only) |
| Local port | 127.0.0.1:8989 |
| Unit | `sonarr.service` |
| Config | `/var/lib/sonarr/.config/NzbDrone/config.xml` (mode 600) |
| Data | `/var/lib/sonarr/.config/NzbDrone/sonarr.db`; TV files in `/vault/media/library/tv` |
| Secrets | none in the repo; Sonarr's API key is in `config.xml` (never paste it anywhere) |

## How it's set up

Source files: `modules/services/arr/sonarr.nix`, `modules/core/overlays.nix`, `modules/services/arr/media.nix`, `modules/network/pia.nix`, `README.md` ("Media stack", "ntfy"), `docs/agents/lessons.md`.

- Stock NixOS `services.sonarr` module, group `media`, so it can read and write `/vault/media`.
- The package comes from the nixpkgs-unstable pin (`modules/core/overlays.nix`), because the 26.05 version was behind (4.0.19 vs 4.0.20).
- `bindaddress = "*"`: it listens on every interface. The firewall opens 8989 only on `tailscale0`, so only this computer and the tailnet can reach it.
- `UMask=0002` so new media files are group-writable. A start script (`preStart`) keeps the config folder at mode 700 and `config.xml` and `sonarr.db` at mode 600, so other local accounts cannot read the API key.
- It needs `services/arr/media` (a build check enforces this) and stops if the game drive goes away. See [Media layout](media-layout.md).
- Sonarr is not on the VPN. Only its searches through [Prowlarr](prowlarr.md) and the downloads in [qBittorrent](qbittorrent.md) use the tunnel.
- `pia-health` (see [PIA VPN](pia-vpn.md)) can stop and start Sonarr after the VPN recovers, to clear indexer back-off, and then triggers an RSS sync on Sonarr's API (`/api/v3/command`).

Menu names inside Sonarr come from the app, not from this repo.

## Hook it up

These are set inside Sonarr and stored in its database, not in the repo.

- **Download client:** qBittorrent at `127.0.0.1`, port `8080`, category `tv-sonarr` (the category name the queue helper in `qbittorrent.nix` looks for). Check: Settings > Download Clients test passes.
- **Indexers:** Prowlarr pushes them in (Prowlarr > Settings > Apps). Check: Settings > Indexers lists Prowlarr's indexers.
- **Root folder:** `/vault/media/library/tv`. Check: Settings > Media Management shows it with free space.
- **Seerr** sends requests here. See [Seerr](seerr.md).
- **Bazarr** reads Sonarr's library for subtitles. See [Bazarr](bazarr.md).
- **Cleanuparr** reads Sonarr's queue. See [Cleanuparr](cleanuparr.md).
- **Phone notifications:** an ntfy connection under Settings > Connect posts to topic `shows` as user `apps` when an episode is imported. Grabs and upgrades do not notify (`README.md`, "ntfy").
- **What's running** checks Sonarr's address every minute and tells your phone (ntfy `uptime`) if it stops answering ([What's running](whats-running.md)).

## Use it

1. **Open it.** `http://127.0.0.1:8989` on the desktop. Check: the series list loads.
2. **Add a show.** Add New, search, pick the root folder `/vault/media/library/tv`, choose a quality profile, add with search. Why: Sonarr then searches Prowlarr and sends a torrent to qBittorrent. Check: Activity > Queue shows the episode downloading.
3. **Watch the import.** When qBittorrent finishes, Sonarr moves the file into the show's folder under `/vault/media/library/tv` and Jellyfin picks it up. Check: the episode turns from missing to downloaded, and your phone gets a `shows` notification.
4. **Fix a stuck grab.** Activity > Queue, remove the item with "blocklist" and search again. Why: a stalled grab blocks a replacement until it is removed (`docs/agents/lessons.md`, Nov 12). Cleanuparr does this automatically after 3 strikes when its cleaner is on.

## Start, stop, restart

Each asks for your password.

```sh
sudo systemctl restart sonarr.service
```

```sh
sudo systemctl stop sonarr.service
```

```sh
sudo systemctl start sonarr.service
```

Check:

```sh
systemctl is-active sonarr.service
```

## Health and logs

```sh
systemctl status sonarr.service --no-pager
```

```sh
curl -s http://127.0.0.1:8989/ping
```

It answers with a short OK message when Sonarr is up (`pia.nix` uses this same `/ping` page).

```sh
nixctl logs sonarr
```

```sh
stat -c '%a %U %n' /var/lib/sonarr/.config/NzbDrone
```

It should print `700 sonarr`. Sonarr's own System > Status and System > Logs pages show health warnings such as a missing root folder or an unreachable download client.

## Turn it on or off for good

The line is `my.services.arr.sonarr.enable = true;` in `hosts/nixos/default.nix`.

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

2. Flip it (`disable` deletes the line, `enable` adds it). Check: `git diff` shows one line.

```sh
nixctl disable services/arr/sonarr
```

3. Commit and push; `check.yml` builds, `promote` moves `main`, Comin switches within about 60 seconds.

```sh
git commit -am "disable sonarr"
```

```sh
git push
```

4. Check:

```sh
gh run list --workflow check.yml --limit 3
```

Then `systemctl is-active sonarr.service`.

## Change its settings

- **In Sonarr:** profiles, root folders, download client, connections. Saved in `sonarr.db`; survives restarts.
- **Updates:** come from the nixpkgs-unstable pin. Updating the flake inputs (`nixctl update`) brings a newer Sonarr. Do not use an in-app updater.
- **Port, bind address, permissions:** `modules/services/arr/sonarr.nix`, then commit and push on `staging`.

## Troubleshooting

| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Page down | Service stopped, often because the game drive is not mounted | `systemctl is-active sonarr.service` and `findmnt /vault/media` | Fix the drive ([Media layout](media-layout.md)), then `sudo systemctl start sonarr.service` |
| Chrome will not open the `ts.net` address | Chrome upgrades `http://*.ts.net` to HTTPS (`docs/agents/lessons.md`) | open `http://127.0.0.1:8989` on the desktop | Use the tailnet IP (`tailscale ip -4`) with `:8989` |
| "Download client unavailable", connection refused to 127.0.0.1:8080 | qBittorrent not running yet | `systemctl is-active qbittorrent.service` | See [qBittorrent](qbittorrent.md) |
| All indexers unavailable | VPN down, so Prowlarr cannot search | `systemctl status pia-health.service --no-pager` | See [PIA VPN](pia-vpn.md); `pia-health` clears the back-off once the tunnel recovers |
| Says the download folder is invisible, import fails with permission denied | The media view lost its group settings | `ls -ld /vault/media/downloads/tv` should show group `media` | See [Media layout](media-layout.md) |
| Sonarr offers an update | Newer release than the pin | none | Wait for the unstable pin to have it; `nixctl update` |

## Remove it

1. Turn it off as above.
2. To delete the code: remove `modules/services/arr/sonarr.nix`, its line in `hosts/nixos/default.nix`, `"sonarr"` from the list near the end of `modules/services/arr/media.nix` and from the loop in `media-stack-boot`, and the `sonarr` lines in `pia-health` in `modules/network/pia.nix`. Run `nixctl check`, then commit and push.
3. What stays: `/var/lib/sonarr` (series list, history, settings) and all TV files in `/vault/media/library/tv`.
4. To get it back: turn it on again; it reuses `/var/lib/sonarr`.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
