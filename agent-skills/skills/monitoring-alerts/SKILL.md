---
name: "monitoring-alerts"
description: "Use when checking whether Riley's machines or services are healthy, reading logs from the desktop or Minty, querying Prometheus or Loki, using Grafana or Uptime Kuma, or sending or deciding on an ntfy phone alert (topics deploy, backup, uptime)."
---

# Monitoring, logs and alerts

The monitoring stack runs on the desktop (`nixos`). Minty sends its figures and logs to it. Read-only checks are always fine; changes go through Nix-forge (skill `nix-forge-changes`).

## Where to look

| Tool | Address (tailnet) | Use |
| --- | --- | --- |
| Prometheus | `https://nixos.taile9f484.ts.net:9090` (ready: `/-/ready`) | numbers: CPU, memory, disk, systemd unit states |
| Node exporter, desktop | `https://nixos.taile9f484.ts.net:9100/metrics` | raw desktop figures |
| Node exporter, Minty | `http://100.117.150.108:9100/metrics` | raw Minty figures (with systemd) |
| Loki | `https://nixos.taile9f484.ts.net:3100` (`/ready`), no web page | logs, kept one year; read them in Grafana. Fluent Bit ships the desktop journal |
| Grafana | `https://nixos.taile9f484.ts.net:3000` | dashboards and log search |
| Uptime Kuma | `https://nixos.taile9f484.ts.net:3001` | up/down checks; posts to ntfy `uptime` |
| Journal, desktop | `https://nixos.taile9f484.ts.net:19531/browse` | desktop logs over HTTP, no sign-in |
| Journal, Minty | `http://100.117.150.108:19531` | Minty logs over HTTP, no sign-in |
| Homepage | `https://nixos.taile9f484.ts.net:3010` | one card per tailnet service with a live up/down dot |
| What's running, desktop | `https://nixos.taile9f484.ts.net:8098` (`/state.json`) | every service and program; red when crashed, stopped or not answering; "Phone alerts: on" under the title |

Quick checks:

```bash
curl -s 'https://nixos.taile9f484.ts.net:9090/api/v1/query?query=up' | jq '.data.result[] | {job: .metric.job, up: .value[1]}'
```

On the machine itself `journalctl -u UNIT -n 50 --no-pager` is simpler (`--user` for Minty's user units like `polystrata`).

## ntfy: phone alerts

Server `https://nixos.taile9f484.ts.net:2586`. Riley's rule: **"observed silence is good"**. ntfy stays quiet unless something is wrong. Never post progress, "done", or tests he didn't ask for.

| Topic | Who posts | When |
| --- | --- | --- |
| `deploy` | the desktop's deploy report | a deploy failed |
| `backup` | nightly n8n export | a run failed |
| `uptime` | Uptime Kuma (until the Dec 2026 cleanup), and What's running (`whats-running-alert`) | Kuma: a monitor changed state. What's running: a service crashed or stopped answering 3 looks in a row (once), and when it is back (quiet) |
| `movies`, `shows`, `music` | Radarr, Sonarr, Lidarr | something was imported |

- Posting needs the `apps` token. On Minty it is `~/.config/overnight-agent/ntfy-token`; use it in a header, never print it: `curl -fsS -H "Authorization: Bearer $(cat ~/.config/overnight-agent/ntfy-token)" -d "MESSAGE" https://nixos.taile9f484.ts.net:2586/TOPIC`.
- A new topic needs a line in the encrypted access list (`tools/ntfy-add-topic.sh` on the desktop, then a PR). Riley does the secret part.

## Deploys

Deploy results go to GitHub as the commit status `deploy/desktop` on `main`, and to ntfy `deploy` only when red. Check: `gh api repos/riley1802/Nix-forge/commits/main/statuses --jq '.[] | select(.context=="deploy/desktop") | "\(.state) \(.description)"'`.

## Gotchas

- Prometheus, Loki, node exporter and the journals have no sign-in on the tailnet. Don't put secrets in log lines.
- Plain `http://nixos.taile9f484.ts.net:PORT` fails in Chrome; use `https://`. Minty's two pages are plain HTTP on the tailnet IP.
- `nvidia-smi` on each machine shows GPU memory and what holds it.

Details: `~/Nix-forge/docs/guides/{prometheus,loki,grafana,uptime-kuma,whats-running,ntfy}.md`.
