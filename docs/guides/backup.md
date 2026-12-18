# Backup

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/infra/backup.nix` · **Last checked:** 2026-12-06

A nightly copy of the desktop's important data to Google Drive, made with restic (the backup program) through rclone (the Google Drive connector). **It is OFF right now**, waiting for one secret: the Google Drive sign-in.

## At a glance
| | |
|---|---|
| Address | none (background job); the copy lands in Google Drive folder `Backups/desktop` |
| Local port | none |
| Unit | `restic-backups-desktop.service` and `restic-backups-desktop.timer` (05:00 nightly), `backup-alert.service` (on failure) |
| Config | `modules/infra/backup.nix`, test `checks/backup.nix` |
| Data | restic repository `rclone:gdrive:Backups/desktop`; Postgres dump at `/var/backup/postgresql/all.sql` |
| Secrets | `secrets/restic-password.age` (exists), `secrets/rclone-drive.age` (**missing**); `/run/agenix/ntfy-passwords` for the alert |

## How it's set up
Source files: `modules/infra/backup.nix`, `checks/backup.nix`, `secrets/secrets.nix`, `hosts/nixos/default.nix`, `README.md` ("Backups").

- On/off line: `my.infra.backup.enable = false;` in `hosts/nixos/default.nix`, with the comment "Off until secrets/restic-password.age and secrets/rclone-drive.age exist". `my.infra.backup.alertTopic = "backup";`.
- **What goes in** (about 289 GB on Dec 2): a fresh dump of every Postgres database (`/var/backup/postgresql`), `/vault/immich` (all of Immich), `/var/lib/sonarr`, `/var/lib/radarr`, `/var/lib/lidarr`, `/var/lib/jellyfin`, `/var/lib/grafana`, `/var/lib/private` (n8n and other DynamicUser services), `/home/rileyt`, plus Vaultwarden's nightly copy and FreshRSS's data folder while those are on (both are on). A missing path fails the run.
- **Also in:** `/data` (Cassini's knowledge folder) once `my.services.cassini-data` is on.
- **Left out:** the music library (lidarr-drive already copies it to Drive) and `/vault/home-backup`; under `/data`, the mail copy (`/data/mail`), the search-index tablespace (`/data/postgres-index`) and `/data/cache` (the `exclude` list). The Postgres dump still holds the index tables' rows; see [Cassini's /data layout](cassini-data.md).
- **Order:** Immich keeps running. Postgres is dumped first (`pg_dumpall` as `postgres` to `all.sql.tmp`, then renamed to `all.sql`), then restic reads the files.
- **When:** daily at 05:00, after lidarr-drive (03:00) and the message router (04:30). `Persistent = true`: a night the desktop was off runs at the next boot. It waits for Postgres and only starts once `/vault` is mounted.
- **Keeps:** 7 daily, 4 weekly, 12 monthly snapshots (one year). Old ones are forgotten and pruned after each backup.
- **After each backup:** `restic check` plus a read of 1% of the data.
- **Where:** repository `rclone:gdrive:Backups/desktop`; restic starts rclone itself; the remote `gdrive` uses Drive's full scope, and the client ID, secret and token come from `secrets/rclone-drive.age` as `KEY='value'` lines.
- **Alerts** ([ntfy](ntfy.md)): if a run fails, `backup-alert.service` posts the last log lines to ntfy topic `backup` on `http://127.0.0.1:2586` as the `apps` user. A good night sends nothing.
- `initialize = true`: the first run creates the repository on Drive.
- The `drive-signin` command is installed even while the backup is off, so the sign-in can be made first.
- `restic-desktop` is the NixOS wrapper for restores (`sudo restic-desktop snapshots`); it exists only once the backup is on.
- The build refuses the backup if Postgres is not on.
- **Losing the restic password loses the backup.** It is encrypted to three keys in `secrets/secrets.nix`: your user key, the desktop's host key, and the spare key on Minty (`~/.ssh/nix-forge-recovery`).
- check.yml runs `checks/backup.nix`, a VM test that backs up three times, checks prune, restores the files and the Postgres dump, and checks that a failed run (and only that) reaches ntfy.

## What is needed to turn it on
1. `secrets/restic-password.age`: **already done** (commit `49dc55b`, "backup: add the restic repository password, encrypted"). Do not make a new one; a new password would lock out backups made with the old one.
2. `secrets/rclone-drive.age`: **missing.** Made by `drive-signin`. Needs your own Google OAuth client ID and client secret (rclone's shared one stops working during 2026), and the Google app must be **published**, not left in Testing, or the sign-in expires after a week (README; https://rclone.org/drive/#making-your-own-client-id).
3. Flip `my.infra.backup.enable` to `true`, commit, push `staging`.

## Hook it up
**Make the Drive sign-in** (about 20 minutes, most of it in Google Cloud Console):
1. **Make a Google client ID.** Why: Drive needs an app identity to sign in. Follow https://rclone.org/drive/#making-your-own-client-id: in Google Cloud Console make a project, enable the Google Drive API, set up the OAuth consent screen and **publish** it, then create an OAuth client of type **Desktop app**. Keep the client ID and client secret on screen. The exact Console clicks are Google's and not in this repo.
2. **Go to the repo.** Why: `drive-signin` refuses to run anywhere else.
```sh
cd /etc/nixos
```
3. **Run the sign-in.** Do this at the desktop itself, because it opens a browser. It asks for the client ID, then the secret (hidden as you type), then opens Google's sign-in.
```sh
drive-signin
```
Pick your Google account and allow access. Check: it prints `Saved secrets/rclone-drive.age. Commit and push it.` The plain values never touch the disk; they go straight into agenix.
4. **Turn it on.** Edit `hosts/nixos/default.nix`: change `my.infra.backup.enable = false;` to `true`. (`nixctl enable infra/backup` does the same edit.) Check:
```sh
grep -n 'my.infra.backup.enable' /etc/nixos/hosts/nixos/default.nix
```
5. **Commit and push both changes on `staging`** (see [GitOps and deploys](gitops-and-deploys.md)):
```sh
git -C /etc/nixos add secrets/rclone-drive.age hosts/nixos/default.nix
```
```sh
git -C /etc/nixos commit -m "backup: Drive sign-in, turn on"
```
```sh
git -C /etc/nixos push origin staging
```
Check: after the deploy, the timer is listed:
```sh
systemctl list-timers restic-backups-desktop.timer --no-pager
```
6. **Run the first backup now instead of waiting for 05:00** (asks for your password; ~289 GB, so the first run takes many hours):
```sh
sudo systemctl start --no-block restic-backups-desktop.service
```
Check: `systemctl status restic-backups-desktop.service --no-pager` says `activating (start)` while it runs, and later the snapshot list (below) shows one snapshot.
7. **Phone alerts:** subscribe to ntfy topic `backup` in the ntfy app.

## Use it
**List snapshots** (asks for your password):
```sh
sudo restic-desktop snapshots
```
**Restore a folder** into `/tmp/restore` (never over the live data), here Grafana's folder as an example:
```sh
sudo restic-desktop restore latest --target /tmp/restore --include /var/lib/grafana
```
Check: `sudo ls /tmp/restore/var/lib/grafana` shows the files. Copy back what you need with the service stopped.

**Restore the databases:** the dump is `/var/backup/postgresql/all.sql` inside the snapshot:
```sh
sudo restic-desktop restore latest --target /tmp/restore --include /var/backup/postgresql/all.sql
```
Loading it back into Postgres is a careful, per-database job; not covered by the config.

**Restore on another computer** (desktop dead): needs restic, rclone, the password (decrypt `secrets/restic-password.age` with Minty's spare key) and the Drive sign-in from `secrets/rclone-drive.age`. Exact steps are not in this repo.

## Start, stop, restart
Each asks for your password.
```sh
sudo systemctl start --no-block restic-backups-desktop.service
```
```sh
sudo systemctl stop restic-backups-desktop.service
```
Stopping mid-run is safe for restic; the next run continues. Skip tonight's run:
```sh
sudo systemctl stop restic-backups-desktop.timer
```
It comes back on the next boot or deploy.

## Health and logs
```sh
systemctl list-timers restic-backups-desktop.timer --no-pager
```
```sh
systemctl status restic-backups-desktop.service --no-pager
```
```sh
journalctl -u restic-backups-desktop.service -n 60 --no-pager
```
```sh
journalctl -u backup-alert.service -n 20 --no-pager
```
```sh
systemctl is-enabled restic-backups-desktop.timer
```
While the backup is off, these report the unit as not found; that is expected.
```sh
command -v drive-signin
```

## Turn it on or off for good
The `enable` line in `hosts/nixos/default.nix`, through GitOps. Turning it off keeps everything on Drive; nothing is deleted.

## Change its settings
In `modules/infra/backup.nix` unless noted, commit, push `staging`:
- **Time:** `OnCalendar = "*-*-* 05:00:00";`.
- **What to keep:** `pruneOpts` (`--keep-daily 7`, `--keep-weekly 4`, `--keep-monthly 12`).
- **What goes in:** the `paths` default list. Add a folder there, or set `my.infra.backup.paths` in `hosts/nixos/default.nix` to replace the whole list.
- **How much data the check reads:** `checkOpts = [ "--read-data-subset=1%" ];`.
- **Alert topic:** `my.infra.backup.alertTopic` in `hosts/nixos/default.nix`.
- **New Drive sign-in** (expired, or a new client): run `drive-signin` again from `/etc/nixos`; it overwrites `secrets/rclone-drive.age`. Commit, push.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| ntfy "Desktop backup failed" | Any failed run; the body has the last log lines | `journalctl -u restic-backups-desktop.service -n 60 --no-pager` | Read the error, fix, start it again |
| Build fails after turning it on | `secrets/rclone-drive.age` missing or not committed | `git -C /etc/nixos ls-files secrets/rclone-drive.age` | Run `drive-signin`, commit the file |
| Log says token expired / `invalid_grant` | Google app left in Testing (7-day sign-in) or access revoked | the journal | Publish the app, run `drive-signin` again |
| Run fails on a missing path | A folder in `paths` doesn't exist | the journal names it | Remove it from `paths` or create it |
| Run never starts | `/vault` not mounted, or Postgres down | `systemctl is-active vault.mount postgresql.service` | See [Disks](disks.md) |
| `drive-signin` says "run it from your Nix-forge checkout" | Wrong folder | `pwd` | `cd /etc/nixos` |
| Wrong password error from restic | A new `restic-password.age` was made | `git -C /etc/nixos log --oneline -- secrets/restic-password.age` | Restore the old file from git history |

## Remove it
1. Set the `enable` line to `false`, push.
2. What stays: every snapshot in Google Drive `Backups/desktop`, the two `.age` files, and `/var/backup/postgresql/all.sql` on the desktop.
3. Get it back: set it to `true`, push; restic continues the same repository.
4. Deleting the Drive folder deletes every backup for good; do it in Google Drive only if you mean it.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
