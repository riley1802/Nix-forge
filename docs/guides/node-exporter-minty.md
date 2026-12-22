# Node exporter on Minty

**Device:** Minty · **Installed by apt** · **Last checked:** 2026-12-06

Publishes Minty's CPU, memory, disk and systemd figures. Homepage's "Minty metrics" card links to them.

## At a glance
| | |
|---|---|
| Unit | `prometheus-node-exporter.service` (system), args in `/etc/default/prometheus-node-exporter` (`--collector.systemd`) |
| Version | 1.7.0 |
| Address | http://100.117.150.108:9100/metrics (listens on every address, no password) |

**Not stored:** nothing keeps these figures over time. The desktop's Prometheus and Grafana were removed in the Dec 2026 cleanup; read them live at the address above.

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
