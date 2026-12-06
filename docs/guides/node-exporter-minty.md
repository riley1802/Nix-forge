# Node exporter on Minty

**Device:** Minty · **Installed by apt** · **Last checked:** 2026-12-06

Publishes Minty's CPU, memory, disk and systemd figures for Prometheus.

## At a glance
| | |
|---|---|
| Unit | `prometheus-node-exporter.service` (system), args in `/etc/default/prometheus-node-exporter` (`--collector.systemd`) |
| Version | 1.7.0 |
| Address | http://100.117.150.108:9100/metrics (listens on every address, no password) |

**Not scraped yet:** the desktop's [Prometheus](prometheus.md) only scrapes itself and the desktop, so these figures aren't in Grafana. Hooking it up means adding `100.117.150.108:9100` as a target in the desktop's Prometheus module (a Nix-forge change).

## Use it
```sh
curl -s http://127.0.0.1:9100/metrics | grep ^node_memory_MemAvailable_bytes
```

## Start, stop, health
```sh
systemctl status prometheus-node-exporter --no-pager
```
```sh
sudo systemctl restart prometheus-node-exporter
```
```sh
journalctl -u prometheus-node-exporter -n 20 --no-pager
```

## Remove it
`sudo apt remove prometheus-node-exporter`.

## Tested
Ran read-only on Minty on Dec 6, 2026: `status`, `is-enabled`, journal, `curl /metrics`. Not run: restart, remove.
