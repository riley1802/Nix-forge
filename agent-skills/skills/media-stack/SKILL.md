---
name: "media-stack"
description: "Use when a task touches Riley's media setup on the desktop: Jellyfin, Immich, Sonarr, Radarr, Lidarr, Prowlarr, Bazarr, Seerr, Cleanuparr, qBittorrent, the PIA VPN tunnel, media folders under /vault/media, the AV1 re-encode loop, or a movie, show or song that didn't arrive."
---

# Media stack (desktop)

All on `nixos`, all on in Nix-forge. Pages are on the tailnet at `https://nixos.taile9f484.ts.net:PORT` (a few still show `http://` in older guides; Chrome needs `https://` on `*.ts.net`).

| App | Unit | Port | Job |
| --- | --- | --- | --- |
| Seerr | `seerr` | 5055 | where Riley asks for a movie or show |
| Sonarr | `sonarr` | 8989 | TV |
| Radarr | `radarr` | 7878 | movies |
| Lidarr | `lidarr` | 8686 | music; library copied to Google Drive 3:00 AM (`lidarr-drive`) |
| Prowlarr | `prowlarr` | 9696 | indexers; searches go through the VPN |
| qBittorrent | `qbittorrent` | 8080 (WebUI login) | downloads, only through the VPN |
| Bazarr | `bazarr` | 6767 | subtitles |
| Cleanuparr | `cleanuparr` | 11011 | clears stalled or failed downloads |
| Jellyfin | `jellyfin` | 8096 (also LAN 192.168.50.101:8096) | watching |
| Immich | `immich-server` | 2283 | photos and videos (its own thing, not the *arr flow) |

## How a request flows

Seerr → Sonarr/Radarr/Lidarr → Prowlarr finds it → qBittorrent downloads into `/vault/media/downloads/incomplete`, then `downloads/{tv,movies,music}` → the app imports into `/vault/media/library/{tv,movies,music}` → Jellyfin shows it, Bazarr adds subtitles, the app posts to ntfy (`shows`, `movies`, `music`).

- `/vault/media` is a bindfs view of `/mnt/game-drive/media` (the 4 TB USB drive, NTFS). Apps use `/vault/media/...` paths, never `/mnt/game-drive/...`. If the game drive isn't mounted, the whole stack stalls: check `findmnt /mnt/game-drive` first.
- Free space: `df -h /mnt/game-drive`. A full drive stops downloads and imports.

## The VPN (PIA WireGuard)

A split tunnel: only qBittorrent and Prowlarr's searches use it (interface `pia`, route table `51820`); the rest of the desktop uses the home connection. Health: `systemctl list-timers pia-health.timer pia-port-forward.timer --no-pager`, `ip route show table 51820`. The port forward refreshes every 15 minutes and sets qBittorrent's listen port itself.

- Campus network blocks VPNs. Never help get around that.

## AV1 re-encode loop

Converts movies (h264, VC-1) to AV1 on the CPU, one at a time, 4 AM to 2 PM. **The original is deleted for good** once the new file passes every check. Status: `cat /var/lib/av1-loop/status.txt`; finished list `/var/lib/av1-loop/done.tsv`; GitHub Actions report `av1-loop-report`. Don't start or change it without Riley.

## Gotchas

- qBittorrent's config is rewritten at every start; change it in Nix-forge, not in its WebUI. Restart is `pkexec systemctl restart qbittorrent`.
- Never delete media, downloads or library files unless Riley asks for that exact thing.
- Seerr's unit name may be `jellyseerr*` on some builds: `systemctl list-units --all 'seerr*' 'jellyseerr*'`.

Details: `~/Nix-forge/docs/guides/media-layout.md`, `pia-vpn.md`, `av1-loop.md` and one guide per app.
