# Loki

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/infra/loki.nix` · **Last checked:** 2026-12-06

Loki stores every log line the desktop writes, for one year, so you can search them in [Grafana](grafana.md). [Fluent Bit](fluent-bit.md) feeds it.

## At a glance
| | |
|---|---|
| Address | https://nixos.taile9f484.ts.net:3100 (API only, tailnet only through Tailscale Serve, no sign-in; since Dec 7, 2026); search logs in [Grafana](grafana.md) Explore |
| Local port | 127.0.0.1:3100 (HTTP), 127.0.0.1:9096 (gRPC, internal) |
| Unit | `loki.service` |
| Config | `modules/infra/loki.nix` |
| Data | `/var/lib/loki` (chunks in `/var/lib/loki/chunks`, rules in `/var/lib/loki/rules`), root NVMe |
| Secrets | none |

## How it's set up
Source files: `modules/infra/loki.nix`, `modules/infra/fluent-bit.nix`, `modules/infra/grafana.nix`, `hosts/nixos/default.nix`, `README.md`.

- On/off line: `my.infra.loki.enable = true;` in `hosts/nixos/default.nix`.
- One program on one disk, no cluster, no tenants (`auth_enabled = false`). HTTP on `127.0.0.1:3100`, gRPC on `127.0.0.1:9096`, log level `warn`.
- Storage: schema `v13`, `tsdb` index on the local filesystem, index period `24h`. The schema starts `2026-01-01`, so Loki accepts any journal line from this year.
- Retention: `retention_period = "8760h"` (365 days) with the compactor deleting older data. The config estimates under 1 GB a year.
- Usage reports to Grafana Labs are off.
- The NixOS module checks the config with `loki -verify-config` at build time, so a broken Loki config fails check.yml instead of the desktop.
- Grafana gets a `Loki` data source (`http://127.0.0.1:3100`) only while Loki is on.

## Hook it up
- **Fluent Bit** pushes the journal to `127.0.0.1:3100`. Labels on each line: `job="journal"`, `host="desktop"`, `unit`, `identifier`, `priority`. Nothing else sends to Loki today.
- **Grafana** reads it. Nothing to set up.
- Another program on this machine can push to `http://127.0.0.1:3100/loki/api/v1/push`. Since Dec 7, 2026 (your pick, for its Homepage card) Tailscale Serve also publishes the API at https://nixos.taile9f484.ts.net:3100 with no sign-in, so a tailnet device could read or push logs too. Loki has no web page: the **Loki** card on [Homepage](homepage.md) opens `/services`, a plain text list of its parts and whether each is running. The firewall stays closed.

## Use it
1. **Search in Grafana.** Why: the easy way. Hamburger menu (three lines, top left), **Explore**, pick **Loki**, switch to **Code**, type `{unit="loki.service"}`, press **Run query**. Check: lines appear.
2. **Narrow it down.** Add a filter after the braces: `{unit="nemotron-speech.service"} |= "VRAM"` keeps lines containing VRAM. `{priority="3"}` is error level. `{identifier="sudo"}` lines written by sudo.
3. **See which labels exist** from a terminal. Why: find the exact unit name to search.
```sh
curl -s http://127.0.0.1:3100/loki/api/v1/labels
```
```sh
curl -s http://127.0.0.1:3100/loki/api/v1/label/unit/values
```
Check: the second one lists unit names such as `grafana.service`.
4. **Pull a few lines without Grafana.**
```sh
curl -s -G http://127.0.0.1:3100/loki/api/v1/query_range --data-urlencode 'query={unit="loki.service"}' --data-urlencode 'limit=5'
```
Check: JSON with `"status":"success"`.

## Start, stop, restart
Each asks for your password. Fluent Bit holds lines in memory and retries while Loki is down, so a short stop loses nothing.
```sh
sudo systemctl restart loki.service
```
```sh
sudo systemctl stop loki.service
```
```sh
sudo systemctl start loki.service
```
Check:
```sh
systemctl is-active loki.service
```

## Health and logs
```sh
curl -s http://127.0.0.1:3100/ready
```
Prints `ready` once Loki is up (it can say something else for its first seconds).
```sh
systemctl status loki.service --no-pager
```
```sh
journalctl -u loki.service -n 50 --no-pager
```
Disk use (asks for your password):
```sh
sudo du -sh /var/lib/loki
```

## Turn it on or off for good
Through GitOps ([GitOps and deploys](gitops-and-deploys.md)). Fluent Bit requires Loki, so turn it off first:
```sh
nixctl disable infra/fluent-bit
```
```sh
nixctl disable infra/loki
```
Commit and push `staging`. Grafana loses its Loki data source on that deploy. Turning back on is the same with `enable`, Loki first.

## Change its settings
In `modules/infra/loki.nix`, commit, push `staging`:
- **Keep logs longer or shorter:** `limits_config.retention_period = "8760h";` (hours; `2160h` is 90 days).
- **Quieter or louder Loki's own log:** `server.log_level`.
- **Do not move** `schema_config` `from` to a later date: Loki refuses lines dated before the first schema ("no schema config found for time").

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Explore shows no Loki lines | Loki down | `curl -s http://127.0.0.1:3100/ready` | `pkexec systemctl restart loki.service`, read its journal |
| Newest lines missing, older ones there | Fluent Bit stopped sending | `systemctl is-active fluent-bit.service` | See [Fluent Bit](fluent-bit.md) |
| Loki answers 500 for a few seconds after start | Normal start-up; Fluent Bit retries (config comment, Dec 2) | `journalctl -u fluent-bit.service -n 20 --no-pager` | Wait a minute |
| "no schema config found for time" | A line older than the schema start date | `journalctl -u loki.service -n 50 --no-pager` | Keep `from` at or before the oldest log you want |
| Root disk filling | Logs grew | `sudo du -sh /var/lib/loki` | Lower `retention_period`, push |

## Remove it
1. `nixctl disable infra/fluent-bit`, `nixctl disable infra/loki`, commit, push `staging`.
2. What stays: `/var/lib/loki` (every stored log line). The systemd journal on the machine is untouched; `journalctl` still works.
3. Get it back: enable both again and push; old data is read again.
4. Wipe it for good (asks for your password, cannot be undone):
```sh
sudo rm -rf /var/lib/loki
```

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
