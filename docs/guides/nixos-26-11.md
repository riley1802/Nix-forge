# The move to NixOS 26.11

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/system/upgrade-2611.nix` · **Written:** 2026-12-27

NixOS 26.05 stops getting security updates after December 31, 2026. This guide covers the move to 26.11: what changed, what to do right after it, how to go back, and which data going back does not fix.

## At a glance
| | |
|---|---|
| Unit | `before-nixos-2611.service` (runs once, before the apps start on 26.11) |
| Unit | `postgres-indexes-2611.service` (rebuilds the text indexes of the Immich and FreshRSS databases once; finds nothing to do after that) |
| Config | `flake.nix` (the version), `modules/system/upgrade-2611.nix` (the copy) |
| Data | the copy: `/var/backup/before-nixos-26.11` (root only) |
| `system.stateVersion` | stays `26.05`. Never change it for an upgrade |

## What changed
| Part | 26.05 | 26.11 | What you notice |
|---|---|---|---|
| Jellyfin | 10.11.11 | 12.4 | New look. Needs one full library scan. Very old third-party apps stop working |
| Plasma | 6.6 | 6.8 | "Plasma (X11)" is gone from the login screen; KDE removed it. X11 programs still run |
| Homepage | 1.12 | 2.8 | nothing expected |
| n8n | 2.34.6 | 2.39.6 | nothing expected |
| Prowlarr | 2.5 | 3.1 | nothing expected |
| Podman | 5.8 | 6.2 | nothing expected; container rules are now nftables |
| NVIDIA driver | 595.71.05 | 595.71.05 | held on purpose, see [NVIDIA driver and GPUs](nvidia-and-gpus.md) |
| Kernel | 6.18.49 | 6.18.71 | loads at the next restart |
| PostgreSQL | 17.11 | 17.12 | same major version, no conversion |
| Radarr, Sonarr, Immich | | | same versions as before: they come from the `nixpkgs-unstable` pin |

Kept working by a setting in this repo:
- **pkexec:** 26.11 no longer installs it unless asked. `modules/system/users.nix` asks (`security.polkit.enablePkexecWrapper`).
- **OpenLogi:** 26.11 has its own module with the same name. `modules/desktop/openlogi.nix` turns that one off and keeps the one that starts the agent at login.

## Right after the switch
1. **Restart the desktop** from the Plasma menu. Why: the new kernel only loads at a restart, and Podman's makers recommend one after this jump.
   Check:
   ```sh
   uname -r
   ```
   It prints `6.18.71`.
2. **See that the copy was made.**
   ```sh
   journalctl -u before-nixos-2611 --no-pager | tail -n 20
   ```
   Check: the last line says `All copied to /var/backup/before-nixos-26.11`.
3. **Scan the Jellyfin library once.** Why: Jellyfin 12 clears the way it grouped versions of a movie, and they look missing until the scan. In Jellyfin: the menu (three lines, top left), **Dashboard**, **Libraries**, **Scan All Libraries**. The first scan is slower than usual; leave Jellyfin running until it ends.
   Check: the progress bar in the Dashboard finishes.
4. **Look for failed units.**
   ```sh
   nixctl status
   ```

## If the copy failed
The apps it protects (Jellyfin, n8n, Vaultwarden, ntfy, Prowlarr, Seerr, Bazarr, qBittorrent, Immich, FreshRSS) stay off, with their data untouched, and the phone gets the "deploy failed" message if ntfy is up. `journalctl -u before-nixos-2611 --no-pager | tail` says why; the likely reason is a full disk. Free some space, then:
```sh
pkexec systemctl restart before-nixos-2611.service
```
```sh
pkexec systemctl start jellyfin n8n vaultwarden ntfy-sh prowlarr seerr bazarr qbittorrent immich-server phpfpm-freshrss
```

## Going back to 26.05
Revert the pull request on `staging` (see [GitOps and deploys](gitops-and-deploys.md)), which deploys like any other change. If the desktop doesn't come up far enough for that, pick the older entry in the start-up menu first; revert the pull request all the same, because Comin follows `main` and may switch the desktop forward again (not tested). Both bring back the old programs and settings.

**It does not bring back old data.** These apps change their database when they first start on 26.11:

| App | After going back without restoring |
|---|---|
| Jellyfin | Its makers say a backup is the only way back from 12 |
| n8n, Prowlarr, Seerr, Bazarr, Vaultwarden, ntfy, FreshRSS | May refuse to start or misbehave; not tested one by one |
| PostgreSQL itself | Fine: same major version |

Photos, media files and downloads are not touched by any of this.

### Put one app's data back
Do this after the desktop is on 26.05 again. Anything the app saved since the move is lost. Example for Jellyfin:
```sh
pkexec systemctl stop jellyfin
```
```sh
pkexec cp -a /var/lib/jellyfin/data /var/lib/jellyfin/data.from-26.11
```
```sh
pkexec cp -a /var/backup/before-nixos-26.11/jellyfin/. /var/lib/jellyfin/
```
```sh
pkexec sh -c 'rm -f /var/lib/jellyfin/data/*.db-wal /var/lib/jellyfin/data/*.db-shm'
```
```sh
pkexec systemctl start jellyfin
```
Check: `systemctl is-active jellyfin` prints `active` and you can sign in.

Why the `rm` step: `-wal` and `-shm` files belong to the newer database; left in place they would be mixed into the old one.

| App | Copy | Where it goes |
|---|---|---|
| Jellyfin | `jellyfin/` | `/var/lib/jellyfin/` |
| n8n | `n8n/` | `/var/lib/private/n8n/` |
| Vaultwarden | `vaultwarden/` | `/var/lib/vaultwarden/` |
| ntfy | `ntfy-sh/` | `/var/lib/private/ntfy-sh/` |
| Prowlarr | `prowlarr/` | `/var/lib/private/prowlarr/` |
| Seerr | `seerr/` | `/var/lib/private/seerr/` |
| Bazarr | `bazarr/` | `/var/lib/bazarr/` |
| qBittorrent | `qbittorrent/` | `/var/lib/qBittorrent/` |
| Immich and FreshRSS databases | `postgres.sql.zst` | a text dump of every database; read it with `zstd -d` and load it with `psql` |

## Remove it
Once 26.11 has run fine for a while: delete `modules/system/upgrade-2611.nix` in a pull request, then the copy:
```sh
pkexec rm -r /var/backup/before-nixos-26.11
```
