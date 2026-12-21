# Journal gateway (desktop)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/status-pages.nix` · **Last checked:** 2026-12-06

`systemd-journal-gatewayd` is a small read-only web page that hands out the desktop's log lines (the systemd journal) over HTTP. n8n workflows use it to read recent log lines per service. It can't change anything.

## At a glance
| | |
|---|---|
| Address | https://nixos.taile9f484.ts.net:19531/browse (tailnet only, through Tailscale Serve, **no sign-in**; since Dec 7, 2026) |
| Local port | 127.0.0.1:19531 |
| Unit | `systemd-journal-gatewayd.socket` (starts `systemd-journal-gatewayd.service` on the first request) |
| Config | `modules/services/status-pages.nix` |
| Data | none of its own; it reads the systemd journal |
| Secrets | none |

## How it's set up
Source files: `modules/services/status-pages.nix`, `hosts/nixos/default.nix`, `README.md`, `docs/agents/nix-agent.md`.

- On/off line: `my.services.status-pages.enable = true;` in `hosts/nixos/default.nix`. The same module also runs the node exporter on `127.0.0.1:9100` (see [Prometheus](prometheus.md)).
- `services.journald.gateway` on port `19531`.
- The NixOS module would listen on every address; this config forces the socket to `127.0.0.1:19531`. n8n reads it there. Since Dec 7, 2026 (your pick, for its Homepage card) Tailscale Serve also publishes it at https://nixos.taile9f484.ts.net:19531 (`modules/network/tailscale.nix`). Nothing is opened on the LAN, and the firewall stays closed.
- Socket-activated: systemd holds the port open and starts the gateway when something connects.
- No sign-in. Anything on the desktop, and any device on the tailnet, can read every log line through it. Minty's gateway is the same.

## Hook it up
- **[n8n](n8n.md):** an HTTP Request node pointed at `http://127.0.0.1:19531/entries?...` (n8n runs on the same machine). The exact workflows that use it live in n8n's own database, not in this repo.
- **Your browser:** https://nixos.taile9f484.ts.net:19531/browse from any tailnet device (or http://127.0.0.1:19531/browse on the desktop) shows a simple log browser (gatewayd's built-in page). It's the **Desktop journal** card on [Homepage](homepage.md).
- From other devices it is not reachable on purpose. To search logs from anywhere, use [Grafana](grafana.md) with [Loki](loki.md).

## Use it
1. **Check it answers.** Why: proves the socket and service work.
```sh
curl -s --max-time 10 -H 'Accept: application/json' http://127.0.0.1:19531/machine
```
Check: JSON with the machine id and `"hostname" : "nixos"` (or similar spacing).
2. **Read one service's lines.** Why: the same call n8n makes. Filter with a journal field after `?`.
```sh
curl -s --max-time 10 -H 'Accept: text/plain' 'http://127.0.0.1:19531/entries?_SYSTEMD_UNIT=grafana.service' | tail -n 10
```
Check: the last ten Grafana log lines print. Swap `grafana.service` for any unit name.
3. **JSON for a workflow.** Same call with `-H 'Accept: application/json'`; each line comes back as one JSON object.

## Start, stop, restart
Each asks for your password.
```sh
sudo systemctl restart systemd-journal-gatewayd.socket
```
```sh
sudo systemctl stop systemd-journal-gatewayd.socket systemd-journal-gatewayd.service
```
```sh
sudo systemctl start systemd-journal-gatewayd.socket
```
Check:
```sh
systemctl is-active systemd-journal-gatewayd.socket
```

## Health and logs
```sh
systemctl status systemd-journal-gatewayd.socket --no-pager
```
```sh
ss -ltn 'sport = :19531'
```
The listen line must show `127.0.0.1:19531`, never `*:19531` or `0.0.0.0:19531`.
```sh
journalctl -u systemd-journal-gatewayd.service -n 30 --no-pager
```

## Turn it on or off for good
It shares the switch with the node exporter. Turning `services/status-pages` off also removes the node exporter, which [Prometheus](prometheus.md) requires, so the build fails unless Prometheus (and Grafana) are off too:
```sh
nixctl disable services/status-pages
```
Commit and push `staging` ([GitOps and deploys](gitops-and-deploys.md)). To drop only the gateway and keep the node exporter, delete the `services.journald.gateway` block and the `systemd.sockets.systemd-journal-gatewayd.listenStreams` lines in `modules/services/status-pages.nix` instead, then push.

## Change its settings
- **Port:** `port = 19531;` and the `"127.0.0.1:19531"` line in `modules/services/status-pages.nix` must change together. Update the n8n workflows that call it.
- Keep the socket on loopback; the tailnet gets it only through Serve. To take it off the tailnet, remove the 19531 entry from `routes` in `modules/network/tailscale.nix` (the next boot runs `serve off` for it) and its Homepage card.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| `curl` says connection refused | Socket not listening | `systemctl is-active systemd-journal-gatewayd.socket` | `sudo systemctl restart systemd-journal-gatewayd.socket` |
| n8n workflow gets nothing | Wrong unit name in its filter | `curl -s --max-time 10 -H 'Accept: text/plain' 'http://127.0.0.1:19531/entries?_SYSTEMD_UNIT=grafana.service' \| tail -n 3` | Use the full unit name with `.service` |
| `curl` hangs | `follow` in the address waits for new lines forever | none | Drop `follow`, or add `--max-time` |

## Remove it
See "Turn it on or off for good". Nothing is stored by the gateway, so nothing is left behind. The journal itself stays.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
