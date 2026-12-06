# Journal gateway on Minty

**Device:** Minty · **Hand-made socket override** · **Last checked:** 2026-12-06

Serves Minty's system logs over HTTP so the desktop's tools can read them. Desktop version: [journal-gateway-desktop](journal-gateway-desktop.md).

## At a glance
| | |
|---|---|
| Unit | `systemd-journal-gatewayd.socket` (system) |
| Override | `/etc/systemd/system/systemd-journal-gatewayd.socket.d/tailnet.conf` (`ListenStream=100.117.150.108:19531`) |
| Address | http://100.117.150.108:19531 (tailnet only, plain HTTP, **no password**) |

Anything on your tailnet, including the phone and the Pi, can read every Minty log here.

## Use it
```sh
curl -s http://100.117.150.108:19531/machine
```
```sh
curl -s -H 'Accept: text/plain' 'http://100.117.150.108:19531/entries?_SYSTEMD_UNIT=ssh.service' | tail -20
```
Or open http://100.117.150.108:19531/browse in a browser.

## Start, stop
```sh
sudo systemctl restart systemd-journal-gatewayd.socket
```
```sh
sudo systemctl disable --now systemd-journal-gatewayd.socket
```

## Health
```sh
systemctl status systemd-journal-gatewayd.socket --no-pager
```

## Remove it
Disable it as above, delete the `tailnet.conf` override, then `sudo systemctl daemon-reload`.

## Tested
Ran read-only on Minty on Dec 6, 2026: `status`, `is-enabled`, `ss`, `GET /` (301), `GET /machine`. Not run: `/entries`, `/browse`, sudo commands.
