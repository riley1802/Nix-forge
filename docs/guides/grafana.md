# Grafana

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/infra/grafana.nix` · **Last checked:** 2026-12-06

Grafana is the web page that draws graphs of the desktop's stats (from [Prometheus](prometheus.md)) and lets you search its logs (from [Loki](loki.md)). You open it in a browser on any device on the tailnet.

## At a glance
| | |
|---|---|
| Address | https://nixos.taile9f484.ts.net:3000 (tailnet only) |
| Local port | 127.0.0.1:3000 |
| Unit | `grafana.service` |
| Config | `modules/infra/grafana.nix`, dashboards in `modules/infra/grafana-dashboards/` |
| Data | `/var/lib/grafana` (named in `modules/infra/backup.nix` as Grafana's settings folder) |
| Secrets | `secrets/grafana-secret-key.age`, decrypted to the agenix path for `grafana-secret-key` (owner `grafana`, mode `0400`) |

## How it's set up
Source files: `modules/infra/grafana.nix`, `modules/network/tailscale.nix`, `hosts/nixos/default.nix`, `README.md`.

- On/off line: `my.infra.grafana.enable = true;` in `hosts/nixos/default.nix`.
- Grafana listens on `127.0.0.1:3000` only. Tailscale Serve (the `tailscale-serve.service` unit from `modules/network/tailscale.nix`) puts HTTPS in front of it on the same port, 3000, for the tailnet. The firewall opens TCP 3000 on `tailscale0` only.
- `root_url` is `https://nixos.taile9f484.ts.net:3000/`, so links Grafana builds point at the tailnet address.
- Sign-in is Grafana's own admin account. The config says it is created on first start as `admin`/`admin` and you change the password in the browser. The password is not in Nix.
- The secret key comes from `secrets/grafana-secret-key.age` through Grafana's file provider, so it never lands in the Nix store. A change to that file restarts Grafana.
- Data sources are provisioned (set by the config, not editable in the web page):
  - `Prometheus` (default), `http://127.0.0.1:9090`.
  - `Loki`, `http://127.0.0.1:3100`, only while `my.infra.loki.enable` is on.
- Dashboards are provisioned from `modules/infra/grafana-dashboards/` by the provider named `nix-forge`, read-only in Grafana (`allowUiUpdates = false`, `disableDeletion = true`). Today there is one: **Node Exporter Full** (grafana.com dashboard 1860, pinned copy of `github.com/rfmoz/grafana-dashboards` at commit `b07d8a9`).
- The build refuses to turn Grafana on unless `infra/prometheus` and `network/tailscale` are on.

## Hook it up
- **Your browser (any tailnet device):** open https://nixos.taile9f484.ts.net:3000. The device must be signed in to Tailscale. Check: the Grafana sign-in page loads with a padlock in the address bar.
- **On the desktop itself:** http://127.0.0.1:3000 also works.
- **Data in:** Grafana reads Prometheus and Loki on loopback. Nothing else feeds it. To get new kinds of numbers in, add them to Prometheus (see [Prometheus](prometheus.md)).
- **Logs in:** [Fluent Bit](fluent-bit.md) sends the journal to Loki, and Grafana reads Loki.

## Use it
1. **Sign in.** Why: everything is behind the admin account. Open the address above, type the user `admin` and your password. Check: you land on the Grafana home page. If this is the very first visit, the password is `admin` and Grafana asks you to set a new one right away; do that.
2. **Open the machine dashboard.** Why: it shows CPU, memory, disk, network and systemd at a glance. Click the hamburger menu (the three stacked lines, top left), then **Dashboards**, then **Node Exporter Full**. Check: graphs fill in. At the top, the `job` box should say `node` and the `nodename`/`node` boxes should point at the desktop (`127.0.0.1:9100`).
3. **Change the time range.** Why: to look back at a problem. Click the clock button at the top right and pick e.g. **Last 24 hours**. Check: the graphs redraw for that span. Prometheus keeps one year.
4. **Search logs.** Why: find what a service printed. Hamburger menu, **Explore**, pick **Loki** in the data source box at the top, switch the query editor to **Code**, type a query, press **Run query** (blue button, top right). Examples:
   - `{unit="grafana.service"}` every line from Grafana.
   - `{unit="comin.service"} |= "error"` Comin lines that contain "error".
   - `{job="journal", priority="3"}` every error-level line on the machine.
   Labels you can filter on: `job`, `host`, `unit`, `identifier`, `priority`. Lines from Nov 26 23:07 to Dec 2 08:00 UTC also carry `backfill="true"` (README). Check: log lines appear under the graph.
5. **Ask Prometheus a question.** Why: a number the dashboard does not show. **Explore**, pick **Prometheus**, type e.g. `node_filesystem_avail_bytes{mountpoint="/vault"}`, run it. Check: a line graph appears.

## Start, stop, restart
Each of these asks for your password (you are in the `wheel` group).
```sh
sudo systemctl restart grafana.service
```
```sh
sudo systemctl stop grafana.service
```
```sh
sudo systemctl start grafana.service
```
Check after any of them:
```sh
systemctl is-active grafana.service
```
It prints `active` when running. A stop lasts until the next boot or deploy; to keep it off, see "Turn it on or off for good".

## Health and logs
```sh
systemctl status grafana.service --no-pager
```
```sh
curl -s http://127.0.0.1:3000/api/health
```
A healthy Grafana answers with JSON that contains `"database": "ok"` (this is Grafana's own health page, not something the config sets).
```sh
journalctl -u grafana.service -n 50 --no-pager
```
```sh
nixctl logs grafana
```
Is the tailnet route there?
```sh
tailscale serve status
```
Look for a line with `:3000` pointing at `http://127.0.0.1:3000`.

## Turn it on or off for good
Through GitOps (see [GitOps and deploys](gitops-and-deploys.md)): in `/etc/nixos` on branch `staging`:
```sh
nixctl disable infra/grafana
```
or
```sh
nixctl enable infra/grafana
```
then commit and push `staging`. When check.yml is green, Comin switches the desktop within about 60 seconds. Turning Grafana off also makes `tailscale-serve.service` turn off the 3000 route.

## Change its settings
- **Add a dashboard:** export the dashboard JSON (from grafana.com or from a dashboard's **Share**, **Export** in Grafana), save it as a new `.json` file in `modules/infra/grafana-dashboards/`, commit and push `staging`. Check: after the deploy it appears under **Dashboards**.
- **Update Node Exporter Full:** replace `node-exporter-full.json` with the file from a newer commit of `github.com/rfmoz/grafana-dashboards` (`prometheus/node-exporter-full.json`), then push.
- **Edit a provisioned dashboard:** the web page cannot save over it (`allowUiUpdates = false`). Edit the JSON file in the repo instead. Saving a copy under a new name in the web page is Grafana's own feature and is stored in `/var/lib/grafana`, not in git (not confirmed from the config).
- **Port or address:** `server.http_port` and `http_addr` in `modules/infra/grafana.nix`. A new port also needs the route in `modules/network/tailscale.nix` and the firewall line.
- **Secret key:** re-encrypt `secrets/grafana-secret-key.age` with agenix from `/etc/nixos` (`AGENIX_RULES=secrets/secrets.nix agenix -e grafana-secret-key.age`), commit and push.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Page does not load from phone/laptop | Device not on tailnet, or Serve route missing | `tailscale serve status` | Sign the device in to Tailscale. If `:3000` is missing, `sudo systemctl restart tailscale-serve.service` |
| `http://nixos.taile9f484.ts.net:3000` times out in Chrome | `*.ts.net` is HTTPS-only in Chrome (nix-agent.md) | none | Use `https://` |
| Graphs say "No data" | Prometheus or the node exporter is down | `systemctl is-active prometheus.service prometheus-node-exporter.service` | See [Prometheus](prometheus.md) |
| Loki missing from the data source list | `my.infra.loki.enable` is off | `nixctl map` | Turn `infra/loki` on |
| Logs search returns nothing | Fluent Bit or Loki down | `systemctl is-active loki.service fluent-bit.service` | See [Loki](loki.md), [Fluent Bit](fluent-bit.md) |
| Grafana fails to start after a secret change | Secret file missing or unreadable | `journalctl -u grafana.service -n 50 --no-pager` | Re-create `secrets/grafana-secret-key.age`, push |
| Forgot the admin password | Password lives only in `/var/lib/grafana` | none | Grafana's docs describe `grafana cli admin reset-admin-password`; the exact command path on this machine is not confirmed from the config |

## Remove it
1. `nixctl disable infra/grafana`, commit, push `staging`.
2. What stays: `/var/lib/grafana` (your password, any saved copies, preferences) and the files in `modules/infra/grafana-dashboards/`. Prometheus and Loki keep their data.
3. To get it back: `nixctl enable infra/grafana`, push. The old `/var/lib/grafana` is picked up again.
4. To wipe it for good (asks for your password, cannot be undone):
```sh
sudo rm -rf /var/lib/grafana
```

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
