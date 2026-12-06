# Fluent Bit

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/infra/fluent-bit.nix` · **Last checked:** 2026-12-06

Fluent Bit reads the systemd journal (every service's log, Podman containers included) and sends each line to [Loki](loki.md), so you can search logs in [Grafana](grafana.md). It runs in the background; there is nothing to open.

## At a glance
| | |
|---|---|
| Address | none (background job) |
| Local port | none of its own; sends to Loki at 127.0.0.1:3100 |
| Unit | `fluent-bit.service` |
| Config | `modules/infra/fluent-bit.nix` |
| Data | `/var/lib/fluent-bit/journal.db` (where it left off in the journal) |
| Secrets | none |

## How it's set up
Source files: `modules/infra/fluent-bit.nix`, `modules/infra/loki.nix`, `hosts/nixos/default.nix`, `README.md`.

- On/off line: `my.infra.fluent-bit.enable = true;` in `hosts/nixos/default.nix`. Picked on Dec 2 over Alloy and Vector.
- Input: the `systemd` journal, tag `journal`. Field names are lowercased with leading underscores removed (`_SYSTEMD_UNIT` becomes `systemd_unit`).
- Cursor: `/var/lib/fluent-bit/journal.db` remembers the last line read, so a restart neither skips nor repeats lines. The unit has `StateDirectory = fluent-bit` because the NixOS module runs it as a DynamicUser with no state folder of its own.
- Memory cap: while Loki can't take lines, it stops reading at `50MB` held in memory and picks up from the cursor later.
- Filter: keeps only `message`, `systemd_unit`, `syslog_identifier`, `priority`.
- Output to Loki at `127.0.0.1:3100` with labels `job=journal`, `host=desktop`, `unit=<systemd_unit>`, `identifier=<syslog_identifier>`, `priority=<priority>`. The line itself is the plain log text.
- Retries: `retry_limit = "no_limits"`. Loki's 5xx and 429 answers are retried with backoff (up to about 33 minutes apart). A 400 (a line Loki will never take) is dropped, so nothing loops forever.
- Starts after `loki.service` and wants it. The build refuses Fluent Bit without Loki.
- Flushes every 5 seconds, log level `warn`.

## Hook it up
Nothing to connect by hand. Any service that writes to the journal (every systemd service and every Podman container here) shows up in Loki automatically, labeled by its unit name. To check a new service arrived:
```sh
curl -s http://127.0.0.1:3100/loki/api/v1/label/unit/values
```
Check: the new unit's name is in the list.

## Use it
There is nothing to operate day to day. Search the results in Grafana: Explore, Loki, `{unit="NAME.service"}`. See [Loki](loki.md) for queries.

## Start, stop, restart
Each asks for your password. Because of the cursor, a stop only delays lines; they are sent after the next start.
```sh
sudo systemctl restart fluent-bit.service
```
```sh
sudo systemctl stop fluent-bit.service
```
```sh
sudo systemctl start fluent-bit.service
```
Check:
```sh
systemctl is-active fluent-bit.service
```

## Health and logs
```sh
systemctl status fluent-bit.service --no-pager
```
```sh
journalctl -u fluent-bit.service -n 50 --no-pager
```
With log level `warn`, an empty or quiet journal is the healthy state. Proof that lines are arriving: Fluent Bit's own unit should be in Loki's list, and a fresh query should return lines from the last minutes.
```sh
curl -s -G http://127.0.0.1:3100/loki/api/v1/query_range --data-urlencode 'query={job="journal"}' --data-urlencode 'limit=3'
```

## Turn it on or off for good
Through GitOps ([GitOps and deploys](gitops-and-deploys.md)), in `/etc/nixos` on `staging`:
```sh
nixctl disable infra/fluent-bit
```
Commit and push. `nixctl enable infra/fluent-bit` brings it back (Loki must be on).

## Change its settings
In `modules/infra/fluent-bit.nix`, commit, push `staging`:
- **Another label:** add the journal field (lowercase, no underscore) to `labelFields`, and add it to the `labels` line of the Loki output. Keep labels few; every distinct value makes a new stream in Loki.
- **Memory limit while Loki is down:** `mem_buf_limit`.
- **How often it sends:** `flush` (seconds).

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| No new lines in Grafana | Fluent Bit stopped | `systemctl is-active fluent-bit.service` | `sudo systemctl restart fluent-bit.service` |
| Its journal shows retries / connection refused | Loki down | `curl -s http://127.0.0.1:3100/ready` | Fix Loki ([Loki](loki.md)); Fluent Bit catches up by itself |
| Lines from a past time span missing | Loki only takes lines up to an hour older than the newest line of the same stream (config comment, first start Dec 2) | none | Expected for old journal days; not fixable after the fact |
| Fails to start, mentions `journal.db` | Cursor file damaged | `journalctl -u fluent-bit.service -n 50 --no-pager` | Stop it, delete `/var/lib/fluent-bit/journal.db` (asks for your password), start it. It then re-reads the whole journal; most older lines are refused by Loki, which is harmless |

## Remove it
1. `nixctl disable infra/fluent-bit`, commit, push `staging`.
2. What stays: the cursor file under `/var/lib/fluent-bit` and everything already in Loki. The journal is untouched.
3. Get it back: `nixctl enable infra/fluent-bit`, push. It continues from the cursor.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
