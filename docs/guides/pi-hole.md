# Pi-hole

**Device:** Raspberry Pi (`raspberrypi`, user `rileyt`, LAN 192.168.50.112, tailnet 100.96.188.54) · **Installed by the Pi-hole script** · **Last checked:** 2026-12-06

Pi-hole is your network's DNS server and ad blocker. The Pi runs Debian 13 (trixie).

Its replacement on the desktop is [AdGuard Home](adguard-home.md). Pi-hole keeps running until you have switched the router and Tailscale over and the desktop has proven itself; that guide has the steps and the way back.

## At a glance
| | |
|---|---|
| Admin page | http://192.168.50.112/admin (302 to the login page) |
| DNS | port 53 on the Pi |
| Unit | `pihole-FTL.service` (system) |
| Versions | Core v6.4.3, Web v6.6, FTL v6.7 (updates out: 6.6, 6.6.1, 6.9) |
| Config | `/etc/pihole/pihole.toml`, `gravity.db`, `dnsmasq.conf` (needs sudo to read) |
| Admin password file | `/etc/pihole/cli_pw` (path only) |
| Also on the Pi | ssh, tailscaled 1.104.5, KDE Connect, LightDM desktop; `wayvnc-control` enabled but no VNC listener |

## Get to the Pi
From Minty (works today):
```sh
ssh rileyt@192.168.50.112
```
From the desktop, SSH fails (no known_hosts entry). See [ssh](ssh.md).

## Use it
- Admin page: http://192.168.50.112/admin. Lost password: `sudo pihole setpassword` on the Pi.
- Pause blocking 5 minutes: `pihole disable 5m`; resume: `pihole enable`.
- Allow a site: `pihole allow example.com`. Block one: `pihole deny example.com`.
- Update block lists: `pihole -g`.

## Start, stop, restart
```sh
sudo systemctl restart pihole-FTL
```
Stopping it stops DNS for every device using the Pi.

## Health and logs
```sh
pihole status
```
Check: FTL listening on 53 and blocking enabled.
```sh
dig @127.0.0.1 doubleclick.net +short
```
Check: `0.0.0.0` (blocked). `dig @127.0.0.1 example.com +short` should give real addresses.
```sh
journalctl -u pihole-FTL -n 30 --no-pager
```
Works without sudo because `rileyt` is in `adm`.

## Update
```sh
pihole -up
```
Then `pihole -v`. Tailscale was installed with apt on the Pi: `sudo apt update && sudo apt upgrade` updates it and Debian.

## Troubleshooting
| Symptom | Check | Fix |
|---|---|---|
| Nothing resolves on the network | `pihole status` | `sudo systemctl restart pihole-FTL` |
| A site is broken | Admin page → Query Log | `pihole allow <domain>` |
| Admin page asks for a password you don't know | | `sudo pihole setpassword` |

## Remove it
`pihole uninstall`. Point your router's DNS somewhere else first.

## Tested
Ran read-only on the Pi on Dec 6, 2026 (over SSH from Minty): `pihole status`, `pihole -v`, the FTL journal, both `dig` checks, `curl -sI /admin/` (302), `systemctl status` for pihole-FTL/ssh/tailscaled, `tailscale status --self`, `kdeconnect-cli -l`. Not run: anything with sudo, enable/disable, allow/deny, `-g`, `-up`.
