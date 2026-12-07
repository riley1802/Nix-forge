# Prometheus and the node exporter

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/infra/prometheus.nix` (Prometheus), `modules/services/status-pages.nix` (node exporter) · **Last checked:** 2026-12-06

Prometheus stores the desktop's machine stats (CPU, memory, disks, network, failed services) for one year. The node exporter is the small program that measures those stats; Prometheus asks it every 15 seconds. You look at the data in [Grafana](grafana.md).

## At a glance
| | |
|---|---|
| Address | https://nixos.taile9f484.ts.net:9090 (Prometheus) and https://nixos.taile9f484.ts.net:9100/metrics (node exporter), tailnet only through Tailscale Serve, no sign-in (since Dec 7, 2026); [Grafana](grafana.md) is still the place to read the data |
| Local port | Prometheus 127.0.0.1:9090, node exporter 127.0.0.1:9100 |
| Unit | `prometheus.service`, `prometheus-node-exporter.service` |
| Config | `modules/infra/prometheus.nix`, `modules/services/status-pages.nix` |
| Data | `/var/lib/prometheus2` (root NVMe) |
| Secrets | none |

## How it's set up
Source files: `modules/infra/prometheus.nix`, `modules/services/status-pages.nix`, `hosts/nixos/default.nix`, `README.md`.

- On/off lines: `my.infra.prometheus.enable = true;` and `my.services.status-pages.enable = true;` in `hosts/nixos/default.nix`.
- Prometheus listens on `127.0.0.1:9090`. Since Dec 7, 2026 (your pick, for its Homepage card) Tailscale Serve publishes it at https://nixos.taile9f484.ts.net:9090 with no sign-in, and the node exporter at https://nixos.taile9f484.ts.net:9100/metrics. The firewall stays closed; Serve is the only way in from the tailnet. Its admin API (delete data, shut down) is off by default and stays off.
- Keeps data for `1y` (one year), in `/var/lib/prometheus2`. The config estimates about 8 GB a year.
- Asks every target every `15s`.
- What it scrapes (the complete list in the config):

  | Job | Target | Label |
  |---|---|---|
  | `node` | `127.0.0.1:9100` (the desktop's node exporter) | `instance="desktop"` |
  | `prometheus` | `127.0.0.1:9090` (its own numbers) | `instance="desktop"` |

- Other devices: **none.** Minty's node exporter (or any other device) is not in the config, so Prometheus does not collect Minty's stats.
- The node exporter is defined in `services/status-pages`, not in `infra/prometheus`, because n8n reads it too. It listens on `127.0.0.1:9100`, firewall closed, with the extra `systemd` collector turned on. That collector adds `node_systemd_unit_state`, which is how n8n workflows spot failed services.
- The build refuses to turn Prometheus on unless the node exporter (status-pages) is on.
- Comin's own metrics also stay on localhost (`modules/core/comin.nix`), but Prometheus does not scrape them.

The unit names `prometheus.service` and `prometheus-node-exporter.service` are the standard NixOS names for these modules; the repo does not spell them out.

## Hook it up
- **Grafana:** already connected as the default data source `Prometheus` (`http://127.0.0.1:9090`). Nothing to do.
- **n8n:** reads `http://127.0.0.1:9100/metrics` directly (status-pages).
- **Your browser:** https://nixos.taile9f484.ts.net:9090 from any tailnet device (or http://127.0.0.1:9090 on the desktop) opens Prometheus's own page. It's the **Prometheus** card on [Homepage](homepage.md); **Desktop metrics** is the node exporter's raw page.
- **Adding another device (not set up today):** that device has to run a node exporter that the desktop can reach over the tailnet, and a new entry goes under `scrapeConfigs` in `modules/infra/prometheus.nix`, shaped like the `node` job with the device's tailnet name and port. Minty's tailnet name in the README is `rileys-minty.taile9f484.ts.net`; whether Minty runs a node exporter is not confirmed from this repo.

## Use it
1. **See what Prometheus collects.** Why: proves both targets answer. On the desktop open http://127.0.0.1:9090, top menu **Status**, then **Targets** (newer versions call it **Target health**). Check: `node` and `prometheus` both show **UP**.
2. **Ask a question.** Why: a quick number without Grafana. On the same page, the **Query** tab, type `up`, press **Execute**. Check: two rows, both value `1`.
3. **Useful queries** (paste into the query box, here or in Grafana Explore):
   - `node_systemd_unit_state{state="failed"} == 1` services that are failed right now.
   - `100 - node_filesystem_avail_bytes{mountpoint="/"} / node_filesystem_size_bytes{mountpoint="/"} * 100` root disk percent used.
   - `node_load5` five-minute load.
   - `prometheus_tsdb_head_samples_appended_total` how many samples it stores (used to measure real disk use per year).
4. **Look from a terminal.** Why: no browser needed.
```sh
curl -s 'http://127.0.0.1:9090/api/v1/query?query=up'
```
Check: the answer contains `"status":"success"` and two results.

## Start, stop, restart
Each asks for your password.
```sh
sudo systemctl restart prometheus.service
```
```sh
sudo systemctl restart prometheus-node-exporter.service
```
```sh
sudo systemctl stop prometheus.service
```
```sh
sudo systemctl start prometheus.service
```
Check:
```sh
systemctl is-active prometheus.service prometheus-node-exporter.service
```
Both lines say `active`.

## Health and logs
```sh
curl -s http://127.0.0.1:9090/-/ready
```
```sh
curl -s http://127.0.0.1:9090/-/healthy
```
```sh
curl -s http://127.0.0.1:9100/metrics | head -n 20
```
```sh
curl -s http://127.0.0.1:9090/api/v1/targets | grep -o '"health":"[a-z]*"'
```
Every line should say `"health":"up"`.
```sh
journalctl -u prometheus.service -n 50 --no-pager
```
```sh
journalctl -u prometheus-node-exporter.service -n 50 --no-pager
```
How much disk does the data use (asks for your password):
```sh
sudo du -sh /var/lib/prometheus2
```

## Turn it on or off for good
Through GitOps ([GitOps and deploys](gitops-and-deploys.md)), in `/etc/nixos` on `staging`:
```sh
nixctl disable infra/prometheus
```
Grafana needs Prometheus, so turn `infra/grafana` off first or the build fails. The node exporter belongs to `services/status-pages`; turning that off also removes the [journal gateway](journal-gateway-desktop.md) and breaks n8n's status workflows, and Prometheus refuses to build without it. Commit, push `staging`; Comin applies it.

## Change its settings
All in `modules/infra/prometheus.nix`, then commit and push `staging`:
- **Keep data longer or shorter:** `retentionTime = "1y";` (e.g. `"90d"`).
- **Scrape more or less often:** `globalConfig.scrape_interval = "15s";`.
- **Add a target:** a new `{ job_name = ...; static_configs = [ { targets = [ "HOST:PORT" ]; labels.instance = "NAME"; } ]; }` block in `scrapeConfigs`.
- **More node exporter collectors:** `enabledCollectors` in `modules/services/status-pages.nix`.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Grafana "No data" | Prometheus down | `systemctl is-active prometheus.service` | `sudo systemctl restart prometheus.service`, then read its journal |
| Target `node` is DOWN | Node exporter down | `curl -s http://127.0.0.1:9100/metrics \| head -n 5` | `sudo systemctl restart prometheus-node-exporter.service` |
| Root disk filling up | Prometheus data grew | `sudo du -sh /var/lib/prometheus2` | Lower `retentionTime`, push |
| Build fails "infra/prometheus needs the node exporter" | status-pages off | `nixctl map` | `nixctl enable services/status-pages` |
| Prometheus will not start after a crash | Damaged data block | `journalctl -u prometheus.service -n 50 --no-pager` | Last resort: stop it, move `/var/lib/prometheus2` aside, start it (loses history) |

## Remove it
1. Turn off `infra/grafana` first, then `nixctl disable infra/prometheus`, commit, push `staging`.
2. What stays: `/var/lib/prometheus2` (all the history) on the root disk. The node exporter keeps running while status-pages is on.
3. Get it back: `nixctl enable infra/prometheus`, push; it reads the old data again.
4. Wipe the history for good (asks for your password, cannot be undone):
```sh
sudo rm -rf /var/lib/prometheus2
```

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
