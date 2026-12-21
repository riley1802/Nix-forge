# FreshRSS

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/freshrss.nix` · **Last checked:** 2026-12-06

FreshRSS is one feed reader for news, blogs, YouTube channels and subreddits, read in the browser or in a phone app that speaks the Google Reader API. n8n can pull items from it too.

## At a glance
| | |
|---|---|
| Address | https://nixos.taile9f484.ts.net:8095 (tailnet only) |
| Local port | 127.0.0.1:8095 (nginx) |
| Unit | `phpfpm-freshrss.service` (the app), `nginx.service` (the web server), `freshrss-updater.timer` (feed refresh), `freshrss-config.service` (setup at start), `freshrss-feeds.service` (one-time starter import) |
| Config | `modules/services/freshrss.nix` |
| Data | articles, feeds and read state in the `freshrss` database of the shared Postgres; settings in the module's data folder (`services.freshrss.dataDir`, default `/var/lib/freshrss`, not set in this repo) |
| Secrets | none in this repo. The API password is set by you in the web page |

## How it's set up
Sources: `modules/services/freshrss.nix`, `modules/network/tailscale.nix`, `modules/infra/backup.nix`, `modules/services/jarvis-hub/jarvis-hub.nix` (shared Postgres note).

- nginx listens on `127.0.0.1:8095` only. Tailscale Serve gives HTTPS on 8095 of the tailnet name. `baseUrl` is `https://nixos.taile9f484.ts.net:8095`.
- Sign-in: none (`authType = "none"`). The tailnet is the lock: anyone on it lands in the `admin` user. Riley's pick.
- API: on (`api.enable = true`), so phone apps and n8n can read it. API apps need an API password you set once on the Profile page.
- Database: the desktop's shared Postgres. The module adds a `freshrss` database and a `freshrss` role that owns it. FreshRSS connects over the socket folder `/run/postgresql` as the `freshrss` system user with peer auth (no password). `freshrss-config` and `freshrss-updater` wait for `postgresql-setup.service`.
- Starting feeds: the original 20 plus the Cards sources added Dec 19 2026 and 41 more added Dec 21 2026 (about 4 more per category, 104 in all), in 12 categories (NixOS, Self-hosting, Local AI, Rust, Astronomy, Gaming, Tech news, Homelab, Local news, U.S. news, National news, World news), written into an OPML file and imported by `freshrss-feeds.service`. It leaves a stamp file in the data folder named after a hash of the list. Changing the list in the module imports it again; FreshRSS skips feeds that already exist, and feeds you deleted stay deleted until the list changes.
- Feed refresh: the upstream `freshrss-updater.timer`. Its schedule comes from the NixOS FreshRSS module, not this repo.
- Backup ([Backup](backup.md)): `modules/infra/backup.nix` would dump Postgres (articles and feeds) and copy the data folder (settings), but `my.infra.backup.enable` is `false` today, so **no automatic backup runs yet**.

## Hook it up
1. **Open it.**
   On a tailnet device open https://nixos.taile9f484.ts.net:8095 (on this PC, http://127.0.0.1:8095 also works through nginx).
   Check: the reader opens straight into the `admin` user with the starter feeds.
2. **Set the API password (once).**
   Why: phone apps and n8n sign in to the API with it, not with a normal password.
   In the web page open your Profile (from the settings/gear menu) and set the API password. Menu names are FreshRSS's own and not confirmed from the config.
   Check: the Profile page shows the API address and says the API password is set.
3. **Phone app.**
   Use any Google Reader API app (FreshRSS's docs list several). Server: `https://nixos.taile9f484.ts.net:8095` (some apps want the full API address shown on the Profile page). User `admin`, the API password from step 2. The phone must be on the tailnet.
   Check: the app lists your categories and unread items.
4. **n8n.**
   Use an HTTP Request node against the API address on the Profile page, signing in as `admin` with the API password. See [n8n](n8n.md).

## Use it
1. **Read.** Pick a category on the left, open an item. Read items are marked as read.
2. **Add a feed.** Use the add (+) button or Subscription management, paste the site or feed address, pick a category.
   Check: the feed shows up with its latest items after a refresh.
3. **Add a YouTube channel or subreddit.** Paste the channel or subreddit address; FreshRSS finds the feed. (FreshRSS behaviour, not confirmed from the config.)
4. **Refresh now.** Use the refresh button in the web page, or run the updater (asks for your password):
   ```sh
   sudo systemctl start freshrss-updater.service
   ```
   Check: `systemctl status freshrss-updater.service --no-pager` shows it ran without errors.
5. **Export or import OPML.** Subscription management, Import / export.

## Start, stop, restart
Each asks for your password.
```sh
sudo systemctl restart phpfpm-freshrss.service
```
```sh
sudo systemctl restart nginx.service
```
```sh
sudo systemctl stop freshrss-updater.timer
```
```sh
sudo systemctl start freshrss-updater.timer
```
nginx only serves FreshRSS here, but restarting it briefly drops the page. Check:
```sh
systemctl is-active phpfpm-freshrss.service nginx.service freshrss-updater.timer
```

## Health and logs
```sh
systemctl status phpfpm-freshrss.service --no-pager
```
```sh
journalctl -u phpfpm-freshrss.service -b -n 50 --no-pager
```
```sh
journalctl -u freshrss-updater.service -n 30 --no-pager
```
```sh
systemctl list-timers freshrss-updater.timer --no-pager
```
```sh
systemctl status freshrss-feeds.service --no-pager
```
```sh
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8095/
```
```sh
ss -ltn 'sport = :8095'
```
- `curl` printing `200` (or a redirect code like `302`) means nginx and FreshRSS answer.
- `list-timers` shows when the next feed refresh runs.
- `freshrss-feeds` should be `active (exited)`: the starter import ran.

## Turn it on or off for good
The full deploy flow (staging, check, promote, Comin) is in [GitOps and deploys](gitops-and-deploys.md); `nixctl` is in [nixctl](nixctl.md).

Line in `hosts/nixos/default.nix`:
```
my.services.freshrss.enable = true; # FreshRSS: feed reader, HTTPS on :8095 through Tailscale Serve, data in the shared Postgres
```
1. ```sh
   cd /etc/nixos && git switch staging && git pull
   ```
2. Set `false` (or `true`), or `nixctl disable services/freshrss` / `nixctl enable services/freshrss`.
3. ```sh
   git commit -am "freshrss: turn off" && git push
   ```
   Check: GitHub, Actions, `check` goes green.
4. Within about 60 s Comin switches. Check: `systemctl is-active phpfpm-freshrss.service`.

The first deploy that adds the `freshrss` database and role restarts Postgres, Immich and the Cassini hub for a few seconds.

## Change its settings
- **Port:** `my.services.freshrss.port` (default 8095). The Tailscale route in `modules/network/tailscale.nix` uses 8095 directly, so change it there too.
- **Starting feeds:** the `feeds` list near the top of `modules/services/freshrss.nix`. A changed list imports again on the next deploy.
- **Turning sign-in on:** `authType` in the module (FreshRSS's NixOS module supports other types; which one to use is a decision, not set today).
- Everyday settings (themes, refresh per feed, filters) live in the web page and its data folder, not in the repo.
- Flow: edit on `staging`, commit, push, wait for the check and Comin, then the `curl` line above.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Page gives 502 Bad Gateway | PHP-FPM pool down | `systemctl is-active phpfpm-freshrss.service` | `sudo systemctl restart phpfpm-freshrss.service` |
| Page gives a database error | Postgres down or the role missing | `systemctl is-active postgresql.service` and `journalctl -u postgresql.service -b -n 30 --no-pager` | Start Postgres; see [PostgreSQL](postgresql.md) |
| No new items | Updater not running or a feed broken | `systemctl list-timers freshrss-updater.timer --no-pager` and `journalctl -u freshrss-updater.service -n 30 --no-pager` | `sudo systemctl start freshrss-updater.timer`; fix or remove the broken feed |
| Phone app won't sign in | API password not set, or wrong API address | Profile page in the web | Set the API password; copy the exact API address from the Profile page |
| A deleted starter feed came back | The `feeds` list in the module changed, so the import ran again | `git log -p modules/services/freshrss.nix` | Delete it again, or remove it from the list |
| Page won't load from the phone | Phone off the tailnet | open the address in the phone browser | Turn Tailscale on |

## Remove it
1. Set `my.services.freshrss.enable = false` and deploy. The app, its nginx site and the Tailscale route go.
2. What stays: the `freshrss` database and role in Postgres, and the data folder. Nothing deletes them.
3. To get it back: set it to `true`. It reuses the same database; the starter import is skipped because its stamp file is still there.
4. To wipe for good (cannot be undone): export your feeds as OPML first, then drop the `freshrss` database (see [PostgreSQL](postgresql.md)) and delete the data folder.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
