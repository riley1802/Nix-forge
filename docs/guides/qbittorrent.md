# qBittorrent

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/arr/qbittorrent.nix` (VPN parts in `modules/network/pia.nix`) · **Last checked:** 2026-12-06

qBittorrent is the torrent client. Sonarr, Radarr and Lidarr send it torrents; it downloads them through the PIA VPN only, into `/vault/media/downloads`, and the apps import the finished files.

## At a glance
| | |
|---|---|
| Address | http://nixos.taile9f484.ts.net:8080 (tailnet only, asks for the WebUI login) |
| Local port | 127.0.0.1:8080 (no login from this computer, which is how Homepage's qBittorrent card reads live stats with no key) |
| Units | `qbittorrent.service`; `qbittorrent-prefer-video.service` + `.timer` (queue helper, every minute) |
| Config | `/var/lib/qBittorrent/qBittorrent/config/qBittorrent.conf` (rewritten on every start) |
| Data | `/var/lib/qBittorrent`; downloads in `/vault/media/downloads` (unfinished in `/vault/media/downloads/incomplete`) |
| Secrets | WebUI user and password hash saved in `/var/lib/qBittorrent/qBittorrent/config/webui-username-line` and `webui-password-line` (never in Git) |

## How it's set up

Source files: `modules/services/arr/qbittorrent.nix`, `modules/network/pia.nix`, `modules/services/arr/media.nix`, `README.md` ("Media stack", "VPN"), `docs/agents/lessons.md` ("Media stack and PIA").

- Stock NixOS `services.qbittorrent` module, WebUI port 8080, started with `--confirm-legal-notice`. Its user is in the `media` group with `UMask=0002`.
- Needs `services/arr/media` and `network/pia` (build checks).
- **Settings written by Nix** (`serverConfig`):
  - Torrent traffic is bound to the `pia` interface.
  - Saves to `/vault/media/downloads`; unfinished files go to `/vault/media/downloads/incomplete`.
  - Queue: at most 12 active downloads, 4 active uploads, 16 active torrents. Torrents slower than 1024 KiB/s down or 10 KiB/s up (for 60 s) do not count toward those limits, so a nearly dead torrent cannot block the rest.
  - `LocalHostAuth = false`: requests from this computer itself skip the password (so the queue helper and `pia-port-forward` work without a stored password). Every other interface still asks.
- **The config file is rewritten on every start** by the NixOS module. A start script saves the WebUI username and password-hash lines first and puts them back, so the login survives. Other settings you change in the WebUI do not survive a restart unless they are in `serverConfig`.
- The config folders are kept at mode 700.
- **VPN and kill switch** (`pia.nix`): the service may only use `lo`, `pia` and `tailscale0`; its DNS goes to `pia-dns` at `127.0.0.2`; it restarts on failure after 5 s; it starts after the tunnel, `pia-dns`, `pia-port-forward` and Tailscale. If the tunnel is down, downloads stop instead of using the home address. This also covers qBittorrent's own web requests (RSS, `.torrent` links).
- **Listening port:** PIA gives a forwarded port. `pia-port-forward` (every 15 minutes) opens that port on the `pia` interface in the firewall and sets it as qBittorrent's listening port through the local API. See [PIA VPN](pia-vpn.md).
- **Queue helper:** `qbittorrent-prefer-video.timer` runs one minute after start and then a minute after each run. If an unfinished `tv-sonarr` or `radarr` torrent sits behind an unfinished `lidarr` one, it moves the movie and show torrents to the top. Stopped torrents are left alone.
- The firewall opens 8080 only on `tailscale0`. The torrent port is only open on the VPN interface.

Menu names inside the WebUI come from qBittorrent, not from this repo.

## Hook it up

- **Sonarr, Radarr, Lidarr:** each has a download client pointing at `127.0.0.1:8080` with its category: `tv-sonarr`, `radarr`, `lidarr`. These are stored in each app, not in the repo. Check: each app's Settings > Download Clients test passes.
- **Category folders:** downloads end up in `/vault/media/downloads/tv`, `/vault/media/downloads/movies` and `/vault/media/downloads/music` (`README.md`). Where each category saves is set in qBittorrent, not in the repo.
- **Cleanuparr** reads the queue ([Cleanuparr](cleanuparr.md)).
- **Phone or another computer:** `http://nixos.taile9f484.ts.net:8080` with Tailscale on, then the WebUI login.

## Use it

1. **Open it.** `http://127.0.0.1:8080` on the desktop. Check: the torrent list loads without a login.
2. **Watch downloads.** Torrents appear when an app grabs one. Check: the category column shows `tv-sonarr`, `radarr` or `lidarr`.
3. **Check it is on the VPN.** See "Health and logs". Why: if the tunnel is down, nothing downloads, by design.
4. **Change the WebUI password.** In the WebUI options, Web UI section. The start script keeps it across restarts. Check: after `sudo systemctl restart qbittorrent.service`, the new password still works from the tailnet.

## Start, stop, restart

Each asks for your password.

```sh
sudo systemctl restart qbittorrent.service
```

```sh
sudo systemctl stop qbittorrent.service
```

```sh
sudo systemctl start qbittorrent.service
```

The forwarded port is not in the Nix settings and the config file is rewritten at each start, so after a restart the listening port may not match until `pia-port-forward` runs again (at most 15 minutes). Push it right away:

```sh
sudo systemctl start pia-port-forward.service
```

Check:

```sh
systemctl is-active qbittorrent.service
```

## Health and logs

```sh
systemctl status qbittorrent.service --no-pager
```

```sh
curl -s http://127.0.0.1:8080/api/v2/app/version
```

It prints the qBittorrent version when the WebUI answers.

```sh
nixctl logs qbittorrent
```

The queue helper's last decisions:

```sh
journalctl -u qbittorrent-prefer-video.service -n 10 --no-pager
```

Normal lines: `categories: ...` and `queue already prefers movies and shows (...)` or `moved N movie/show torrents ahead of N albums`.

```sh
systemctl list-timers qbittorrent-prefer-video.timer --no-pager
```

Which interfaces it may use (should list `lo pia tailscale0`):

```sh
systemctl show -p RestrictNetworkInterfaces qbittorrent.service
```

The current listening port, as qBittorrent sees it:

```sh
curl -s http://127.0.0.1:8080/api/v2/app/preferences | grep -o '"listen_port":[0-9]*'
```

Compare it with the last `Forwarded port ... refreshed` line:

```sh
journalctl -u pia-port-forward.service -n 20 --no-pager
```

## Turn it on or off for good

The line is `my.services.arr.qbittorrent.enable = true;` in `hosts/nixos/default.nix`. `pia.nix` still adds settings to `qbittorrent.service` while the VPN is on, so run `nixctl check` before pushing.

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

2. Flip it and check the config. Check: `git diff` shows one line and `nixctl check` ends with `RESULT: OK`.

```sh
nixctl disable services/arr/qbittorrent
```

```sh
nixctl check
```

3. Commit and push.

```sh
git commit -am "disable qbittorrent"
```

```sh
git push
```

4. Check:

```sh
gh run list --workflow check.yml --limit 3
```

Then `systemctl is-active qbittorrent.service`.

## Change its settings

- **Anything that must last** (paths, queue limits, interface): edit `serverConfig` in `modules/services/arr/qbittorrent.nix`, commit and push on `staging`. Changes made only in the WebUI are lost at the next restart, except the WebUI login.
- **Categories** are created by the apps and kept by qBittorrent; not in the repo.
- **Queue helper:** the `preferVideo` script and its timer in the same file.
- **Forwarded port:** not set by hand; `pia-port-forward` handles it.

## Troubleshooting

| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Nothing downloads, all stalled | VPN tunnel down (kill switch) | `systemctl status pia-health.service --no-pager` | [PIA VPN](pia-vpn.md); `pia-health` retries every 5 minutes |
| Downloads crawl, few peers | Listening port does not match the forwarded port | the `listen_port` and `pia-port-forward` checks above | `sudo systemctl start pia-port-forward.service` |
| Many albums queued, nothing moves | Stalled torrents hold the active slots (`docs/agents/lessons.md`, Nov 12) | the WebUI list | Remove and blocklist the stalled grabs in the app; turn on Cleanuparr's stall rule |
| WebUI works on the desktop, not from the tailnet | `tailscale0` did not exist at start | `systemctl is-active tailscaled.service` | `sudo systemctl restart qbittorrent.service` |
| Chrome will not open the `ts.net` address | Chrome upgrades `http://*.ts.net` to HTTPS | `curl -s http://127.0.0.1:8080/api/v2/app/version` | Use the tailnet IP (`tailscale ip -4`) with `:8080` |
| A setting changed in the WebUI is back to the old value | The config is rewritten on start | none | Put it in `serverConfig` |
| Apps say "connection refused" to 127.0.0.1:8080 | qBittorrent not running | `systemctl is-active qbittorrent.service` | Start it; if the drive is missing see [Media layout](media-layout.md) |
| "Couldn't find index of network interface 'pia'" in the log | Started before the tunnel | `nixctl logs qbittorrent` | `sudo systemctl restart qbittorrent.service` |

## Remove it

1. Turn it off as above.
2. To delete the code: remove `qbittorrent.nix`, its line in `hosts/nixos/default.nix`, `"qbittorrent"` in the list near the end of `media.nix` and in the `media-stack-boot` loop, and the qBittorrent parts of `pia.nix` (the `qbittorrent` service block, `qbittorrent.service` in `pia-client-refresh`, the `setPreferences` call in `pia-port-forward`). Run `nixctl check`, then commit and push.
3. What stays: `/var/lib/qBittorrent` (torrent list, saved login) and every file in `/vault/media/downloads`.
4. To get it back: turn it on again; it reuses `/var/lib/qBittorrent`.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
