# Immich

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/immich.nix` · **Last checked:** 2026-12-06

Immich is the self-hosted photo and video backup and gallery. The phone app uploads the camera roll to the desktop over the tailnet, and the web page shows the library with face and search features.

## At a glance
| | |
|---|---|
| Address | https://nixos.taile9f484.ts.net:2283 (tailnet only) |
| Local port | 127.0.0.1:2283 (on this PC: http://127.0.0.1:2283) |
| Unit | `immich-server.service`, plus `immich-machine-learning.service`, `redis-immich.service`, `immich-media-directory.service`, and the shared `postgresql.service` |
| Config | `modules/services/immich.nix`; version pin in `modules/core/overlays.nix` |
| Data | photos and videos in `/vault/immich` (mode 0700, user and group `immich`); database in the shared Postgres on the root disk |
| Secrets | none in this repo |

## How it's set up
Sources: `modules/services/immich.nix`, `modules/core/overlays.nix`, `modules/network/tailscale.nix`, `README.md` (Immich section and firewall list), `modules/infra/backup.nix`.

- Server: Immich 3.3.5 from the nixpkgs-unstable pin, because nixos-26.05 packages 2.7.5, which is marked insecure.
- The server listens on `127.0.0.1:2283`. Tailscale Serve gives HTTPS on 2283 of the tailnet name. The firewall accepts 2283 on `tailscale0` only; the home network and the VPN cannot reach it. `openFirewall` stays false.
- Library: `/vault/immich` on the vault disk. A small unit, `immich-media-directory.service`, creates that folder after `vault.mount` and before the server starts; if `/vault` is not mounted, the server stays down instead of writing to the wrong disk.
- Database: the NixOS Immich module's own Postgres database in the desktop's shared Postgres (the same server FreshRSS and the Cassini hub use). Its name and role come from the module's defaults and are not set in this repo. See [PostgreSQL](postgresql.md).
- Redis: the module's local unix socket (`redis-immich.service`).
- Machine learning (faces, smart search) runs on the CPU with one worker. No GPU is given to it: the RTX 3050 runs the desktop and the GTX 1660 SUPER runs Jarvis's voice.
- Admin account: the config does not create one. The first visit creates it.
- Needs `hardware/disks` on (for `/vault`).
- Backup ([Backup](backup.md)): `modules/infra/backup.nix` would copy `/vault/immich` and dump Postgres nightly, but `my.infra.backup.enable` is `false` in `hosts/nixos/default.nix` today, so **no automatic backup runs yet**.

## Hook it up
1. **Make the admin account (once).**
   Why: the first visitor becomes admin, so do it before any untrusted device is on the tailnet.
   On this PC open http://127.0.0.1:2283 and follow the sign-up page. Leave open registration off.
   Check: you can sign in, and the admin settings are visible.
2. **Phone: Tailscale.**
   Why: the server is tailnet only.
   Install Tailscale on the phone and sign in to the same tailnet (it is already needed for ntfy).
   Check: in the phone's browser, https://nixos.taile9f484.ts.net:2283 opens.
3. **Phone: the Immich app.**
   Install Immich from the Play Store, App Store or F-Droid. Use a 3.3.x app so it matches server 3.3.5.
4. **Point the app at the server.**
   Server endpoint: `https://nixos.taile9f484.ts.net:2283`. Sign in.
   Check: the app shows your library (empty at first).
5. **Turn on backup.**
   Tap the cloud icon, select the camera album (Android: Camera; iOS: Recents), and enable backup. Album sync mirrors phone albums on the server if you want it.
   Check: the backup screen counts uploaded items going up.
6. **Keep it running in the background.**
   Android: exempt Immich from battery optimization. iOS: Settings, General, Background App Refresh, Immich on. iOS schedules uploads itself; opening the app uploads sooner. Uploads are Wi-Fi only unless you change it in the app.
   The app checksums files and skips ones already on the server.

## Use it
- Browse and search: open the web page or app. Search and face grouping fill in after the machine-learning jobs run (CPU, so a large first upload takes a while).
- Watch background jobs: in the web page, Administration, Jobs (Immich's own menus, not confirmed from the config).
- Share or download: Immich's own features in the web page.
- Help: https://docs.immich.app/features/mobile-backup

## Start, stop, restart
Each asks for your password.
```sh
sudo systemctl restart immich-server.service
```
```sh
sudo systemctl restart immich-machine-learning.service
```
```sh
sudo systemctl stop immich-server.service immich-machine-learning.service
```
```sh
sudo systemctl start immich-server.service immich-machine-learning.service
```
Check:
```sh
systemctl is-active immich-server.service immich-machine-learning.service redis-immich.service postgresql.service
```
Every line should say `active`.

## Health and logs
```sh
systemctl status immich-server.service --no-pager
```
```sh
journalctl -u immich-server.service -b -n 50 --no-pager
```
```sh
journalctl -u immich-machine-learning.service -b -n 50 --no-pager
```
```sh
nixctl logs immich-server
```
```sh
curl -s http://127.0.0.1:2283/api/server/ping
```
```sh
systemctl status immich-media-directory.service --no-pager
```
```sh
findmnt /vault
```
```sh
df -h /vault
```
- The ping is Immich's own API (not set in the config); `{"res":"pong"}` means the server answers.
- `findmnt /vault` must show the vault disk; without it the library is unreachable and the server stays down by design.
- `df -h /vault` shows free space for photos.
- In Grafana: Explore, Loki, `{unit="immich-server.service"}`.

## Turn it on or off for good
The full deploy flow (staging, check, promote, Comin) is in [GitOps and deploys](gitops-and-deploys.md); `nixctl` is in [nixctl](nixctl.md).

Line in `hosts/nixos/default.nix`:
```
my.services.immich.enable = true; # Immich: self-hosted photo/video backup and gallery
```
1. ```sh
   cd /etc/nixos && git switch staging && git pull
   ```
2. Set `false` (or `true`), or `nixctl disable services/immich` / `nixctl enable services/immich`.
3. ```sh
   git commit -am "immich: turn off" && git push
   ```
   Check: GitHub, Actions, `check` goes green.
4. Within about 60 s Comin switches. Check: `systemctl is-active immich-server.service`.

## Change its settings
- Port, listen address, library path: the `services.immich` block in `modules/services/immich.nix`. Moving the library also means moving the files and changing `immich-media-directory`. A port change also needs `modules/network/tailscale.nix` and the firewall line.
- Version: `modules/core/overlays.nix` (Immich comes from the unstable pin). After a server update, update the phone app to the same minor version.
- In-app settings (storage template, machine learning models, users) are in Immich's Administration page and stored in its database, not in this repo.
- Flow: edit on `staging`, commit, push, wait for the check and Comin, then `systemctl is-active immich-server.service` and the ping above.
- Careful: a change to another module's Postgres databases or roles (FreshRSS, Cassini hub) restarts Postgres, and Immich with it, for a few seconds on that deploy.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| App says server unreachable | Phone off the tailnet | open https://nixos.taile9f484.ts.net:2283 in the phone browser | Turn Tailscale on in the phone |
| Server down after boot | `/vault` not mounted | `findmnt /vault` and `systemctl status immich-media-directory.service --no-pager` | Fix the disk mount (see the disks module), then `sudo systemctl start immich-server.service` |
| Server crash-loops | Database not ready or a bad update | `journalctl -u immich-server.service -b -n 80 --no-pager` and `systemctl is-active postgresql.service` | Start Postgres; if it began after a version change, roll back with `nixctl rollback` |
| Faces/search empty | ML still working through the library on CPU | `journalctl -u immich-machine-learning.service -b -n 30 --no-pager` | Wait; watch Administration, Jobs |
| App refuses the server version | App and server versions differ | compare the app's version to 3.3.5 | Update the app to 3.3.x |
| Uploads stall on the phone | Battery optimization or background refresh off | phone settings | Exempt Immich (Android) or turn on Background App Refresh (iOS) |

## Remove it
1. Set `my.services.immich.enable = false` and deploy. The services, firewall port and Tailscale route go.
2. What stays: every photo in `/vault/immich`, and Immich's database in the shared Postgres. Nothing deletes them.
3. To get it back: set it to `true`. Immich starts with the same library and database.
4. To wipe for good (cannot be undone): delete `/vault/immich` and drop Immich's database in Postgres (see [PostgreSQL](postgresql.md)). Copy the photos somewhere else first if you want to keep them.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
