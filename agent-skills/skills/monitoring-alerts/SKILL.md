---
name: "monitoring-alerts"
description: "Use when checking whether Riley's machines or services are healthy, reading logs from the desktop or Minty, using the What's running page or its phone alerts, or sending or deciding on an ntfy phone alert (topics deploy, backup, uptime)."
---

# Monitoring, logs and alerts

Health is read live; nothing stores machine figures or logs over time any more (Prometheus, Loki, Grafana and Uptime Kuma were removed in the Dec 2026 cleanup). Read-only checks are always fine; changes go through Nix-forge (skill `nix-forge-changes`).

## Where to look

| Tool | Address (tailnet) | Use |
| --- | --- | --- |
| What's running, desktop | `https://nixos.taile9f484.ts.net:8098` (`/state.json`) | every service and program, who started it, red when crashed, stopped or not answering; "Phone alerts: on" under the title |
| What's running, Minty | `https://rileys-minty.taile9f484.ts.net:8098` | the same page for the laptop (no alerts) |
| Node exporter, desktop | `https://nixos.taile9f484.ts.net:9100/metrics` | live desktop figures, systemd unit states included |
| Node exporter, Minty | `http://100.117.150.108:9100/metrics` | live Minty figures (with systemd) |
| Journal, desktop | `https://nixos.taile9f484.ts.net:19531/browse` | desktop logs over HTTP, no sign-in |
| Journal, Minty | `http://100.117.150.108:19531` | Minty logs over HTTP, no sign-in |
| Homepage | `https://nixos.taile9f484.ts.net:3010` | one card per tailnet service with a live up/down dot |

Quick checks:

```bash
curl -s https://nixos.taile9f484.ts.net:8098/state.json | jq '{problems, alerts}'
```

On the machine itself `journalctl -u UNIT -n 50 --no-pager` is simpler (`--user` for Minty's user units like `polystrata`).

## ntfy: phone alerts

Server `https://nixos.taile9f484.ts.net:2586`. Riley's rule: **"observed silence is good"**. ntfy stays quiet unless something is wrong. Never post progress, "done", or tests he didn't ask for.

| Topic | Who posts | When |
| --- | --- | --- |
| `deploy` | the desktop's deploy report | a deploy failed |
| `backup` | nightly n8n export | a run failed |
| `uptime` | What's running (`whats-running-alert`) | a service crashed or its address stopped answering 3 looks in a row (once), and when it is back (quiet) |
| `movies`, `shows`, `music` | Radarr, Sonarr, Lidarr | something was imported |

- What the `uptime` alerts watch: each desktop module adds its own address with `my.monitoring.whats-running.checks`; the Pi-hole checks are in `hosts/nixos/default.nix`. Not covered: the whole desktop off, ntfy itself down, Minty, and services with no web address that hang without crashing.
- Posting needs the `apps` token. On Minty it is `~/.config/overnight-agent/ntfy-token`; use it in a header, never print it: `curl -fsS -H "Authorization: Bearer $(cat ~/.config/overnight-agent/ntfy-token)" -d "MESSAGE" https://nixos.taile9f484.ts.net:2586/TOPIC`.
- A new topic needs a line in the encrypted access list (`tools/ntfy-add-topic.sh` on the desktop, then a PR). Riley does the secret part.

## Deploys

Deploy results go to GitHub as the commit status `deploy/desktop` on `main`, and to ntfy `deploy` only when red. Check: `gh api repos/riley1802/Nix-forge/commits/main/statuses --jq '.[] | select(.context=="deploy/desktop") | "\(.state) \(.description)"'`.

## Gotchas

- What's running, the node exporters and the journals have no sign-in on the tailnet. Don't put secrets in log lines.
- Plain `http://nixos.taile9f484.ts.net:PORT` fails in Chrome; use `https://`. Minty's two pages are plain HTTP on the tailnet IP.
- `nvidia-smi` on each machine shows GPU memory and what holds it.

Details: `~/Nix-forge/docs/guides/{whats-running,ntfy,journal-gateway-desktop}.md`.
