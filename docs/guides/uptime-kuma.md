# Uptime Kuma

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/uptime-kuma.nix` · **Last checked:** 2026-12-06

Uptime Kuma checks that services answer (web pages, ports, pings) and shows the history on a dashboard and on status pages. When a check changes state it posts to the ntfy topic `uptime`, so the phone hears about it.

## At a glance
| | |
|---|---|
| Address | https://nixos.taile9f484.ts.net:3001 (tailnet only) |
| Local port | 127.0.0.1:3001 (on this PC: http://127.0.0.1:3001) |
| Unit | `uptime-kuma.service` |
| Config | `modules/services/uptime-kuma.nix` (stock NixOS module, only turned on) |
| Data | `/var/lib/uptime-kuma` (its database, `kuma.db`, holds every monitor, notification and status page) |
| Secrets | none in this repo. Your Kuma login and the ntfy token you paste in are stored in Kuma's database |

## How it's set up
Sources: `modules/services/uptime-kuma.nix`, `modules/network/tailscale.nix`, `README.md` (firewall list and ntfy section).

- The stock nixos-26.05 Uptime Kuma module, turned on with no other settings. The process listens on `127.0.0.1:3001` (the module default).
- Tailscale Serve gives HTTPS on 3001 of the tailnet name. The firewall accepts 3001 on `tailscale0` only; the home network and the VPN cannot reach it.
- Monitors, notifications, users and status pages are made in the web page and stored in its database. None of them are in this repo.
- Its alerts go to ntfy's `uptime` topic as the `apps` user (README, ntfy section).

## Hook it up
1. **Open it and make the login (first visit only).**
   On this PC open http://127.0.0.1:3001 (or https://nixos.taile9f484.ts.net:3001 on a tailnet device). The first visit asks you to create the admin login; that flow is Kuma's own and not confirmed from the config.
   Check: you land on the dashboard.
2. **Connect it to ntfy.**
   Why: so a down service pings your phone.
   Read the token: `pkexec cat /run/agenix/ntfy-passwords` (asks for your password; use the `apps_token` value). In Kuma: Settings, Notifications, Setup Notification, type ntfy. Server URL `http://127.0.0.1:2586`, topic `uptime`, and the token as an access token. Menu names are Kuma's own.
   Check: press Kuma's Test button; the phone gets a message on `uptime`. See [ntfy](ntfy.md).
3. **Add monitors.** For the desktop's own services, loopback addresses are the simplest (no tailnet needed), for example:

| Service | Monitor type and address |
|---|---|
| n8n | HTTP, `http://127.0.0.1:5678` |
| Immich | HTTP, `http://127.0.0.1:2283/api/server/ping` |
| FreshRSS | HTTP, `http://127.0.0.1:8095` |
| Vaultwarden | HTTP, `http://127.0.0.1:8222/alive` |
| ntfy | HTTP, `http://127.0.0.1:2586/v1/health` |
| Portainer | HTTP, `http://127.0.0.1:9000` |
| Postgres | TCP port, `127.0.0.1` port `5432` |

   The health paths are each app's own (see each guide); the ports come from the modules.
   Nod was removed on Dec 21, 2026: if you made a monitor for it, delete it here or it will stay red.
   Check: each monitor turns green.

## Use it
- Dashboard: green is up, red is down; click a monitor for its history and response time.
- Pause a monitor during planned work so it doesn't alert (the Pause button on the monitor).
- Status page: Status Pages, New Status Page, pick monitors. It is served by Kuma on the same tailnet address.

## Start, stop, restart
Each asks for your password.
```sh
sudo systemctl restart uptime-kuma.service
```
```sh
sudo systemctl stop uptime-kuma.service
```
```sh
sudo systemctl start uptime-kuma.service
```
Check:
```sh
systemctl is-active uptime-kuma.service
```

## Health and logs
```sh
systemctl status uptime-kuma.service --no-pager
```
```sh
journalctl -u uptime-kuma.service -b -n 50 --no-pager
```
```sh
nixctl logs uptime-kuma
```
```sh
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:3001/
```
```sh
ss -ltn 'sport = :3001'
```
`curl` printing `200` or a redirect code (`302`) means the page answers.

## Turn it on or off for good
The full deploy flow (staging, check, promote, Comin) is in [GitOps and deploys](gitops-and-deploys.md); `nixctl` is in [nixctl](nixctl.md).

Line in `hosts/nixos/default.nix`:
```
my.services.uptime-kuma.enable = true; # Uptime Kuma: uptime monitoring and status pages
```
1. ```sh
   cd /etc/nixos && git switch staging && git pull
   ```
2. Set `false` (or `true`), or `nixctl disable services/uptime-kuma` / `nixctl enable services/uptime-kuma`.
3. ```sh
   git commit -am "uptime-kuma: turn off" && git push
   ```
   Check: GitHub, Actions, `check` goes green.
4. Within about 60 s Comin switches. Check: `systemctl is-active uptime-kuma.service`.

## Change its settings
Almost everything is in Kuma's web page. The module only turns it on; the NixOS module's other options (`services.uptime-kuma.settings`, such as its port) would go in `modules/services/uptime-kuma.nix`. A port change also needs `modules/network/tailscale.nix` and the firewall line. Flow: edit on `staging`, commit, push, wait for the check and Comin, then the `curl` line above.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Dashboard won't load | Service stopped | `systemctl is-active uptime-kuma.service`, `nixctl logs uptime-kuma` | `sudo systemctl restart uptime-kuma.service` |
| A monitor is red but the app works in the browser | Wrong address in the monitor, or it checks a tailnet URL while Tailscale is down | open the monitor's address with `curl -s -o /dev/null -w '%{http_code}\n' ADDRESS` | Use the loopback address from the table above |
| No phone alert | ntfy notification not attached to the monitor, or wrong token | Kuma's Test button on the notification | Attach the notification to each monitor; paste the current `apps_token` |
| Lost all monitors after a change | Kuma started with an empty data folder | `ls -la /var/lib/uptime-kuma` | Copy the old `kuma.db` back into `/var/lib/uptime-kuma` with the service stopped (the module comment says this is where it must be) |

## Remove it
1. Set `my.services.uptime-kuma.enable = false` and deploy. The service and its Tailscale route go.
2. What stays: `/var/lib/uptime-kuma` with all monitors and history.
3. To get it back: set it to `true`; everything is still there.
4. To wipe for good: delete `/var/lib/uptime-kuma` (root, cannot be undone).

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
