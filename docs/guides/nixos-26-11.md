# The move to NixOS 26.11

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/system/upgrade-2611.nix` · **Written:** 2026-12-27

NixOS 26.05 stops getting security updates after December 31, 2026. This guide covers the move to 26.11: what changed, what to do right after it, how to go back, and which data going back does not fix.

## At a glance
| | |
|---|---|
| Unit | `before-nixos-2611.service` (runs once, before the apps start on 26.11) |
| Unit | `postgres-indexes-2611.service` (rebuilds the text indexes of the Immich and FreshRSS databases once, at the first restart; finds nothing to do after that) |
| Config | `flake.nix` (the version), `modules/system/upgrade-2611.nix` (the copy) |
| Restore command | `/var/backup/before-nixos-26.11/restore`, for after going back; see [Put the old data back](#put-the-old-data-back) |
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
1. **Restart the desktop** from the Plasma menu. Why: the new kernel only loads at a restart, the new PostgreSQL usually only starts then (and rebuilds its text indexes before Immich and FreshRSS start), and Podman's makers recommend one after this jump.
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

**It does not bring back old data.** These apps change their database when they first start on 26.11, and some of them refuse to run on 26.05 after that. Tested in a virtual machine:

| App | On 26.05 again, without its old data |
|---|---|
| Jellyfin | crashes and restarts over and over |
| Bazarr | stops right after it starts |
| ntfy | refuses to start, so no phone alerts |
| qBittorrent | worked in one run; in another it refused the local apps (error 403) after a messy start |
| Vaultwarden, Seerr, Prowlarr, FreshRSS | answer as before |
| n8n, Immich | not tested |

Photos, media files and downloads are not touched by any of this.

### Put the old data back
Do this once the desktop is on 26.05 again and has been restarted. One command, with the names of the apps that broke. What those apps saved since the move is gone from them (Jellyfin watch history, for example); the newer files are kept in `/var/backup/before-nixos-26.11/newer`.
```sh
pkexec sh /var/backup/before-nixos-26.11/restore jellyfin bazarr ntfy-sh
```
It prints one line per app, ending in `data from before 26.11 is back`. Run it once per app: a second run would overwrite the kept newer files.

Check: open Jellyfin and sign in, then:
```sh
systemctl is-active jellyfin bazarr ntfy-sh
```
It prints `active` three times.

The same command knows `qbittorrent`, `n8n`, `prowlarr`, `seerr` and `vaultwarden`. Restore those only if they really don't work. For Vaultwarden it means losing every password you saved since the move.

Immich and FreshRSS keep their data in PostgreSQL. PostgreSQL itself goes back without a restore, but it then warns about a "collation version mismatch", because its text indexes were sorted by the newer C library. Rebuild them after that restart:
```sh
pkexec runuser -u postgres -- reindexdb --all
```
```sh
pkexec runuser -u postgres -- psql -d postgres -c 'alter database immich refresh collation version' -c 'alter database freshrss refresh collation version' -c 'alter database postgres refresh collation version' -c 'alter database template1 refresh collation version'
```
Check: the second command prints `ALTER DATABASE` four times.

If Immich or FreshRSS still doesn't work, the copy of their data is `postgres.sql.zst`, a text dump of every database. There is no one-line restore for it; read it with `zstd -d` and load it with `psql`.

## Remove it
Once 26.11 has run fine for a while: delete `modules/system/upgrade-2611.nix` in a pull request, then the copy:
```sh
pkexec rm -r /var/backup/before-nixos-26.11
```

## Tested
Dec 27, 2026, before the merge:
- The full 26.11 system built on the desktop's own runner.
- A NixOS 26.05 virtual machine with this repo's modules was switched to 26.11 and back. Jellyfin, Bazarr, Seerr, Prowlarr, qBittorrent, Vaultwarden, ntfy, SearXNG, FreshRSS, Homepage and a stand-in for Crawl4AI answered before and after. The Jellyfin user could sign in, the ntfy user and the 105 FreshRSS feeds were still there, and `pkexec` worked.
- Back on 26.05, Jellyfin, Bazarr and ntfy failed as in the table above. The `restore` command brought all three back, with the old Jellyfin user. The index commands ran clean too (without Immich, which wasn't in that machine).

The live switch, the same day: the copy finished in 17 seconds and every app came up, but the switch counted as failed because the n8n export hung; see [n8n workflow export](n8n-export.md) and `docs/agents/lessons.md`.

Not tested before the merge: the live desktop, free disk space, n8n, Immich, Sonarr, Radarr and Lidarr on 26.11, the NVIDIA driver and Plasma on real screens, RustDesk, the PIA tunnel, and Comin doing the switch.
