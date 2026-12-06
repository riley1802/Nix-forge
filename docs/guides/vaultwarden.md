# Vaultwarden

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/vaultwarden.nix` · **Last checked:** 2026-12-06

Vaultwarden is a Bitwarden-compatible password server. The Bitwarden apps on the phone, on Minty and in the browser sync with the desktop instead of Google. It is the first step of moving passwords off Google.

## At a glance
| | |
|---|---|
| Address | https://nixos.taile9f484.ts.net:8222 (tailnet only) |
| Local port | 127.0.0.1:8222 |
| Unit | `vaultwarden.service`; nightly copy `backup-vaultwarden.timer` / `backup-vaultwarden.service` |
| Config | `modules/services/vaultwarden.nix`; options in `hosts/nixos/default.nix` |
| Data | `/var/lib/vaultwarden` (SQLite database, keys, attachments) |
| Backup copy | `/var/backup/vaultwarden` (mode 0700, owner `vaultwarden`), made at 04:45 |
| Secrets | none in this repo. Your vault is encrypted with your master password, which only you know |

## How it's set up
Sources: `modules/services/vaultwarden.nix`, `modules/network/tailscale.nix`, `modules/infra/backup.nix`, `hosts/nixos/default.nix`.

- The process listens on `127.0.0.1:8222` (`ROCKET_ADDRESS`, `ROCKET_PORT`). Tailscale Serve gives HTTPS on 8222 of the tailnet name; the Bitwarden apps require HTTPS. `domain` is `nixos.taile9f484.ts.net:8222`.
- Database: SQLite, one file in `/var/lib/vaultwarden`. It does not use the shared Postgres.
- Sign-up: `my.services.vaultwarden.signups`, default `false`. It was on only until Riley made his account (Dec 4); it is off now.
- Admin page: off (no `ADMIN_TOKEN`). No mail server, so no email verification and no invites by mail. Push sync (Bitwarden's relay) is off; apps pick up changes when they open or refresh.
- Off the tailnet: the apps keep an encrypted copy and can unlock and read it, but cannot save or change logins until they reach the server again.
- **Backup timer:** the NixOS Vaultwarden module's `backup-vaultwarden.service` copies the database with SQLite's online backup, plus the other files (keys, attachments), into `/var/backup/vaultwarden`. This repo sets its timer to `04:45` every day and creates the folder (the backup script stops if it is missing).
- **Off-site copy is not running yet.** The idea is that the nightly restic run at 05:00 (`modules/infra/backup.nix`, see [Backup](backup.md)) sends `/var/backup/vaultwarden` to Google Drive. But `my.infra.backup.enable` is `false` in `hosts/nixos/default.nix`, so today the copy only sits on this same disk.

## Hook it up
1. **Phone, Minty and browser: Tailscale.**
   Why: the server is tailnet only.
   Check: https://nixos.taile9f484.ts.net:8222 opens the Vaultwarden web vault in that device's browser.
2. **Bitwarden app: point it at this server.**
   Why: by default the apps talk to Bitwarden's cloud.
   On the app's sign-in screen, change the server or region choice to self-hosted and enter `https://nixos.taile9f484.ts.net:8222`. (The menu wording is the Bitwarden app's own, not confirmed from the config.)
   Check: signing in with your email and master password shows your vault.
3. **Browser extension.** Same as the app: self-hosted, same address.
4. **Let someone else in (only if needed).**
   Why: sign-up is closed.
   Set `my.services.vaultwarden.signups = true;` in `hosts/nixos/default.nix`, deploy (see Change its settings), let them make the account, then set it back to `false` and deploy again.
   Check: after the second deploy, the web vault's create-account option no longer works.

## Use it
- Save, edit and autofill logins in the Bitwarden app or extension. Changes sync to the server when the app is on the tailnet.
- Force a sync: in the app, use its Sync option (Bitwarden's own menu).
- Web vault: https://nixos.taile9f484.ts.net:8222 for bulk edits, import (for example a Google Passwords CSV export) and export.
- Make your own export now and then (web vault, Tools, Export vault). That file is unencrypted unless you pick an encrypted format, so store it carefully.

## Start, stop, restart
Each asks for your password.
```sh
sudo systemctl restart vaultwarden.service
```
```sh
sudo systemctl stop vaultwarden.service
```
```sh
sudo systemctl start vaultwarden.service
```
Make a backup copy now (outside the 04:45 schedule):
```sh
sudo systemctl start backup-vaultwarden.service
```
Check:
```sh
systemctl is-active vaultwarden.service
```
```sh
systemctl show backup-vaultwarden.service -p Result -p ExecMainExitTimestamp
```
`Result=success` with a fresh time means the copy worked.

## Health and logs
```sh
systemctl status vaultwarden.service --no-pager
```
```sh
journalctl -u vaultwarden.service -b -n 50 --no-pager
```
```sh
nixctl logs vaultwarden
```
```sh
curl -s http://127.0.0.1:8222/alive
```
```sh
ss -ltn 'sport = :8222'
```
```sh
systemctl list-timers backup-vaultwarden.timer --no-pager
```
```sh
systemctl status backup-vaultwarden.service --no-pager
```
```sh
journalctl -u backup-vaultwarden.service -n 20 --no-pager
```
- `/alive` is Vaultwarden's own health page (not set in the config); it prints a timestamp when the server is up.
- `list-timers` shows the next 04:45 run and the last one.
- `backup-vaultwarden.service` is normally `inactive (dead)` between runs; that is fine. Look at its last result, not at "inactive".
- Seeing the copy itself needs root: `sudo ls -l /var/backup/vaultwarden`.

## Turn it on or off for good
The full deploy flow (staging, check, promote, Comin) is in [GitOps and deploys](gitops-and-deploys.md); `nixctl` is in [nixctl](nixctl.md).

Line in `hosts/nixos/default.nix`:
```
my.services.vaultwarden.enable = true; # Vaultwarden: password server, HTTPS on :8222 through Tailscale Serve
```
1. ```sh
   cd /etc/nixos && git switch staging && git pull
   ```
2. Set `false` (or `true`), or `nixctl disable services/vaultwarden` / `nixctl enable services/vaultwarden`.
3. ```sh
   git commit -am "vaultwarden: turn off" && git push
   ```
   Check: GitHub, Actions, `check` goes green.
4. Within about 60 s Comin switches. Check: `systemctl is-active vaultwarden.service`.

Turning it off leaves your apps working read-only from their cached copy.

## Change its settings
Options (put them in `hosts/nixos/default.nix`):
```
my.services.vaultwarden.port = 8222;                          # also change modules/network/tailscale.nix
my.services.vaultwarden.signups = false;                      # true only while someone makes an account
my.services.vaultwarden.backupDir = "/var/backup/vaultwarden"; # where the 04:45 copy goes
```
- Backup time: `timers.backup-vaultwarden.timerConfig.OnCalendar` in the module (`"04:45"`).
- Other Vaultwarden settings go in the module's `config` block (names from https://github.com/dani-garcia/vaultwarden/blob/main/src/config.rs).
- Flow: edit on `staging`, commit, push, wait for the check and Comin, then `curl -s http://127.0.0.1:8222/alive`.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| App says it can't reach the server | Device off the tailnet, or wrong server address | open https://nixos.taile9f484.ts.net:8222 in that device's browser | Turn Tailscale on; set the self-hosted address exactly |
| App unlocks but won't save | Offline: it is using its cached copy | same as above | Reconnect to the tailnet, then sync |
| Server not answering | Service stopped or crashed | `systemctl is-active vaultwarden.service`, `nixctl logs vaultwarden` | `sudo systemctl restart vaultwarden.service` |
| Changes from the phone don't show on Minty | Push sync is off | none | Sync in the app, or reopen it |
| Backup copy old or missing | Timer off or the run failed | `systemctl list-timers backup-vaultwarden.timer --no-pager`, `journalctl -u backup-vaultwarden.service -n 20 --no-pager` | `sudo systemctl start backup-vaultwarden.service`; the folder must exist (the module creates it) |
| New person can't make an account | Sign-up is off on purpose | `grep -n vaultwarden /etc/nixos/hosts/nixos/default.nix` | Turn `signups` on briefly, as in Hook it up |

## Restore from the 04:45 copy
Only if the live data is damaged. Root steps, each asks for your password.
1. Stop the server so nothing writes during the restore.
   ```sh
   sudo systemctl stop vaultwarden.service
   ```
2. Keep the damaged folder aside, then copy the backup in and give it back to the `vaultwarden` user.
   ```sh
   sudo mv /var/lib/vaultwarden /var/lib/vaultwarden.broken
   ```
   ```sh
   sudo cp -a /var/backup/vaultwarden /var/lib/vaultwarden
   ```
   ```sh
   sudo chown -R vaultwarden:vaultwarden /var/lib/vaultwarden
   ```
   The backup folder's file names come from the NixOS module's backup script and are not confirmed from this repo; check them first with `sudo ls -l /var/backup/vaultwarden`.
3. Start it and check.
   ```sh
   sudo systemctl start vaultwarden.service
   ```
   Check: `curl -s http://127.0.0.1:8222/alive` answers and the app shows your vault after a sync.

## Remove it
1. Set `my.services.vaultwarden.enable = false` and deploy. The server, its backup timer and the Tailscale route go.
2. What stays: `/var/lib/vaultwarden` and `/var/backup/vaultwarden`. Nothing deletes them. Your apps keep a cached, read-only copy.
3. To get it back: set it to `true`. Same data, same accounts.
4. To wipe for good (cannot be undone): export your vault from the web vault first, then delete both folders.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
