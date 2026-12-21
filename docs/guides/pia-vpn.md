# PIA VPN

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/network/pia.nix` · **Last checked:** 2026-12-06

A Private Internet Access WireGuard tunnel used only by the torrent side of the media stack. qBittorrent and Prowlarr can only reach the internet through it; the rest of the desktop keeps the normal home connection (a "split tunnel").

## At a glance
| | |
|---|---|
| Address | none (network tunnel and background jobs) |
| Local port | `127.0.0.2:53` (`pia-dns`, DNS for the VPN-only apps) |
| Units | `pia-wireguard.service`, `pia-client-refresh.service`, `pia-dns.service`, `pia-dns-vpn-route.service`, `prowlarr-vpn-route.service`, `pia-port-forward.service` + `.timer`, `pia-health.service` + `.timer` |
| Config | `modules/network/pia.nix`; public PIA files `pia/ca.rsa.4096.crt`, `pia/pia-servers.json`; written at start: `/etc/wireguard/pia.conf` (mode 600, holds the private key), `/etc/pia-arr/resolv.conf` |
| Data | `/var/lib/pia` (`servers.json`, `connection.tsv`, `port-forward.json`, `arr-indexer-backoff-cleared`) |
| Secrets | `secrets/pia-credentials.age`, decrypted to `/run/agenix/pia-credentials` (line 1 username, line 2 password) |

## How it's set up

Source files: `modules/network/pia.nix`, `modules/services/arr/qbittorrent.nix`, `modules/services/arr/prowlarr.nix`, `secrets/secrets.nix`, `README.md` ("VPN", "Media stack"), `docs/agents/lessons.md` ("Media stack and PIA").

**What goes through the tunnel**

| Traffic | Through PIA? | How |
|---|---|---|
| qBittorrent (torrents, its RSS and `.torrent` downloads) | yes, only | bound to interface `pia`; may only use `lo`, `pia`, `tailscale0` |
| Prowlarr searches | yes, only | marked `0x7072` by `prowlarr-vpn-route`, routed by table `51820`; may only use `lo`, `pia`, `tailscale0` |
| DNS for those two | yes | they use `127.0.0.2` (`pia-dns`), whose upstream lookups are marked the same way |
| Sonarr, Radarr, Lidarr, Bazarr, Jellyfin, the desktop | no | normal route on `enp132s0` |

Traffic from Prowlarr to `127.0.0.0/8` and to the tailnet `100.64.0.0/10` is not marked, so the local apps and a tailnet browser still reach it.

**`pia-wireguard.service` (the tunnel)**

1. Reads the login from `/run/agenix/pia-credentials` and gets a token, first from PIA's main API, then from PIA's own servers. Credentials and tokens go to `curl` on its input, never on the command line, so other accounts cannot see them with `ps`.
2. Picks a Canadian server that allows port forwarding, in this order: `vancouver438`, other Vancouver servers, `ca`, `ca_ontario`, `ca_toronto`, `ca_ontario-so`, then any other Canadian region. It uses `/var/lib/pia/servers.json` if present, otherwise the copy in the repo.
3. For each server: makes a new WireGuard key, registers it, checks the answer is a real address, key and port, writes `/etc/wireguard/pia.conf`, brings `pia` up, and tests `https://1.1.1.1/cdn-cgi/trace` through it. It keeps the first server whose test says `loc=CA`.
4. Routing: the tunnel lives in table `51820`. Only traffic from the tunnel's own address uses it (rule priority 100); marked traffic uses it too (rule priority 110).
5. Saves the server in `/var/lib/pia/connection.tsv` and refreshes `servers.json` through the tunnel. Logs `PIA tunnel pia is up via <server> ...`.
6. It gives up after about 45 seconds of trying (start timeout 90 s) and has no automatic restart (an automatic restart once held up a deploy for good). `pia-health` retries instead.

Reverse-path filtering is set to `loose`, because torrent replies arrive on `pia` while normal traffic uses the router.

**`pia-client-refresh.service`**: each tunnel start creates a new `pia` interface. This restarts Prowlarr and qBittorrent if they are already running, so they pick up the new interface.

**`pia-dns.service` + `pia-dns-vpn-route.service`**: `dnsproxy` on `127.0.0.2:53`, forwarding to Cloudflare over DNS-over-TLS (`1.1.1.1`, `1.0.0.1`). The route unit marks its upstream traffic so lookups leave through the tunnel. `/etc/pia-arr/resolv.conf` (`nameserver 127.0.0.2`) is mounted as `/etc/resolv.conf` inside qBittorrent and Prowlarr.

**Kill switch**: table `51820` also holds an `unreachable default` route under the tunnel's own, so marked traffic fails while the tunnel is down. `RestrictNetworkInterfaces` on qBittorrent and Prowlarr blocks the home interface completely (this also covers IPv6).

**`pia-port-forward.service` + `.timer`** (every 15 minutes, on the quarter hour; catches up after the desktop was off): asks PIA for a forwarded port (signature saved in `/var/lib/pia/port-forward.json`, renewed when it expires within a day), keeps it bound, opens that port on `pia` only (TCP and UDP, firewall rules tagged `pia-port-forward-tcp`/`-udp`), and sets it as qBittorrent's listening port through `http://127.0.0.1:8080`. Logs `Forwarded port <n> refreshed; expires <date>`.

**`pia-health.service` + `.timer`** (every 5 minutes, and once at boot):

- Probes `https://1.1.1.1/cdn-cgi/trace` through `pia`. `loc=CA` means healthy: logs `PIA tunnel is passing traffic (loc=CA)`.
- If not: restarts `pia-wireguard`, waits up to about 2 minutes, probes up to 3 times. If it recovers: runs `pia-client-refresh`, stops Sonarr, Radarr, Lidarr and Prowlarr for a moment to clear the "indexer failed" back-off in their databases, starts them again (Prowlarr first), triggers an RSS sync in each, and refreshes the forwarded port. If not: logs `did not recover; will try again on the next check`.
- The first healthy check after this code was deployed did that clear once as well; the stamp `/var/lib/pia/arr-indexer-backoff-cleared` records it, so later healthy checks only probe.

## Hook it up

- A new app that must use the VPN needs what qBittorrent and Prowlarr have in `pia.nix`: start after `pia-wireguard`, `RestrictNetworkInterfaces = lo pia tailscale0`, the `resolv.conf` mount, and either binding to `pia` or a cgroup mark rule like `prowlarr-vpn-route`. Add it to `pia-client-refresh` too.
- [qBittorrent](qbittorrent.md) and [Prowlarr](prowlarr.md) both require this module (build check).
- Tailscale is not the torrent VPN; they are separate.

## Use it

1. **Is the tunnel up?** Check: `pia` is listed with state `UNKNOWN` or `UP` (WireGuard shows `UNKNOWN`; that is normal).

```sh
ip link show pia
```

2. **Does it exit in Canada?** Why: this is the same probe `pia-health` uses. Check: the `loc=` line says `CA`.

```sh
curl -4 -s --max-time 20 --interface pia https://1.1.1.1/cdn-cgi/trace
```

3. **Which server?** Check: the last start line names it.

```sh
journalctl -u pia-wireguard.service -b -n 20 --no-pager
```

4. **Forwarded port.** Check: a recent `Forwarded port ... refreshed` line.

```sh
journalctl -u pia-port-forward.service -n 20 --no-pager
```

## Start, stop, restart

Each asks for your password.

Reconnect (picks a server again; qBittorrent and Prowlarr get restarted by `pia-client-refresh`):

```sh
sudo systemctl restart pia-wireguard.service
```

Then refresh the port right away:

```sh
sudo systemctl start pia-port-forward.service
```

Run the health check now:

```sh
sudo systemctl start pia-health.service
```

Stop the tunnel (torrents and Prowlarr searches stop; nothing leaks to the home connection):

```sh
sudo systemctl stop pia-wireguard.service
```

`pia-health` will start it again within 5 minutes. To keep it down, also stop the health timer:

```sh
sudo systemctl stop pia-health.timer
```

Check after any of these:

```sh
systemctl is-active pia-wireguard.service pia-dns.service
```

## Health and logs

```sh
systemctl list-timers pia-health.timer pia-port-forward.timer --no-pager
```

```sh
journalctl -u pia-health.service -n 20 --no-pager
```

```sh
nixctl logs pia-wireguard
```

```sh
systemctl status pia-dns.service --no-pager
```

```sh
ss -lun 'sport = :53'
```

That should include `127.0.0.2:53`.

```sh
ip rule show
```

Look for `lookup 51820` lines at priority 100 (from the tunnel address) and 110 (`fwmark 0x7072`).

```sh
ip route show table 51820
```

Expect a default route via `pia` and the `unreachable default` kill-switch line.

```sh
systemctl is-active prowlarr-vpn-route.service pia-dns-vpn-route.service
```

Root-only views (they ask for your password; never paste their output anywhere, `pia.conf` holds a private key):

```sh
sudo wg show pia
```

```sh
sudo nft list chain ip filter nixos-fw
```

Look for the `pia-port-forward-tcp` and `pia-port-forward-udp` rules.

## Turn it on or off for good

The line is `my.network.pia.enable = true;` in `hosts/nixos/default.nix`. qBittorrent and Prowlarr require it, so turn those off first.

1. Go to the repo on staging. Check: `git status` says `On branch staging`.

```sh
cd /etc/nixos
```

```sh
git switch staging
```

```sh
git pull
```

2. Flip it and let nixctl check the dependencies. Check: `nixctl check` ends with `RESULT: OK`.

```sh
nixctl disable network/pia
```

```sh
nixctl check
```

3. Commit and push.

```sh
git commit -am "disable pia"
```

```sh
git push
```

4. Check:

```sh
gh run list --workflow check.yml --limit 3
```

## Change its settings

- **PIA login:** edit the secret with the two commands below. It needs one of the keys listed in `secrets/secrets.nix` (yours, the desktop's, or the Minty recovery key). In the editor, line 1 is the username and line 2 the password. Then commit and push the `.age` file on `staging`; the new login is used after the deploy, not after a plain restart (`docs/agents/nix-agent.md`).

```sh
cd /etc/nixos/secrets
```

```sh
agenix -e pia-credentials.age
```

- **Server order or region:** the `sort_by` list in the `connect` script in `pia.nix`.
- **DNS upstream:** `piaDnsConfigFile` in `pia.nix`.
- **Check and refresh intervals:** `OnCalendar` of `pia-health` (`*:0/5`) and `pia-port-forward` (`*:0/15`).

Commit and push on `staging`.

## Troubleshooting

| Symptom | Cause | Check | Fix |
|---|---|---|---|
| `pia-wireguard` failed, log says `HTTP 401` | Wrong PIA login | `journalctl -u pia-wireguard.service -b -n 30 --no-pager` | Fix the secret (above) |
| Log says `no PIA meta server answered` or `no Canadian PIA server answered` | PIA servers down or home internet down | same log | Wait; `pia-health` retries every 5 minutes. A dead favourite server is skipped automatically |
| Tunnel shows active but nothing downloads | The session died while the unit stayed "active" | the `curl --interface pia` probe | `pia-health` restarts it within 5 minutes; or `sudo systemctl restart pia-wireguard.service` |
| Prowlarr: every indexer unavailable | Tunnel was down | `journalctl -u pia-health.service -n 40 --no-pager` | It clears the back-off after recovery; see [Prowlarr](prowlarr.md) |
| Slow torrents, few peers | Forwarded port not applied | `journalctl -u pia-port-forward.service -n 20 --no-pager` | `sudo systemctl start pia-port-forward.service` |
| Port-forward log says `no PIA server record matches the tunnel endpoint` | Server list changed | `sudo cat /var/lib/pia/connection.tsv` | `sudo systemctl restart pia-wireguard.service` |
| `pia-wireguard` refuses to start ("start request repeated too quickly") | 5 starts in 5 minutes | `systemctl status pia-wireguard.service --no-pager` | `sudo systemctl reset-failed pia-wireguard.service`, then start it |
| Whole desktop slow after a change | The full desktop was put on the VPN (was ~1.1 MB/s, `docs/agents/lessons.md`) | `ip route show default` should use `enp132s0` | Keep the split tunnel |

## Remove it

1. Turn off qBittorrent and Prowlarr, then this module, as above.
2. To delete the code: remove `modules/network/pia.nix`, the `pia/` folder, its line in `hosts/nixos/default.nix`, the `pia-credentials.age` entry in `secrets/secrets.nix` and `secrets/pia-credentials.age`. Run `nixctl check`, then commit and push.
3. What stays: `/var/lib/pia` and `/etc/wireguard/pia.conf` on disk until deleted by hand (`/etc/wireguard/pia.conf` holds a private key; delete it with `sudo rm` once the module is gone). The PIA account itself is untouched.
4. To get it back: restore the files from Git and turn it on; it registers a fresh key at start.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
