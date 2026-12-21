# Prowlarr

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/arr/prowlarr.nix` (VPN routing in `modules/network/pia.nix`) · **Last checked:** 2026-12-06

Prowlarr keeps the list of torrent indexers (search sites) in one place and hands them to Sonarr, Radarr and Lidarr. Every search it makes leaves through the PIA VPN, never through the home connection.

## At a glance
| | |
|---|---|
| Address | http://nixos.taile9f484.ts.net:9696 (tailnet only) |
| Local port | 127.0.0.1:9696 |
| Units | `prowlarr.service`, `prowlarr-vpn-route.service` (its VPN routing) |
| Config | `config.xml` and `prowlarr.db` under `/var/lib/prowlarr` |
| Data | `/var/lib/prowlarr`, a link into `/var/lib/private` (root-only) |
| Secrets | none in the repo; indexer logins and API keys live in Prowlarr's database |

## How it's set up

Source files: `modules/services/arr/prowlarr.nix`, `modules/network/pia.nix`, `README.md` ("Media stack", "VPN"), `docs/agents/lessons.md` ("Media stack and PIA").

- Stock NixOS `services.prowlarr` module. It runs as a systemd dynamic user, which is why its data sits in `/var/lib/private/prowlarr` with `/var/lib/prowlarr` pointing there (`pia.nix` comment).
- `bindaddress = "*"`; the firewall opens 9696 only on `tailscale0`, for the web page.
- It needs `network/pia` (a build check enforces this). It does not need the media drive.
- **How the VPN routing works** (all in `pia.nix`):
  - `prowlarr-vpn-route.service` adds firewall rules that mark everything Prowlarr sends with mark `0x7072`, except traffic to `127.0.0.0/8` (the other apps on this computer) and `100.64.0.0/10` (the tailnet, so your browser gets its replies).
  - Marked traffic uses routing table `51820`, which only has the PIA tunnel, and leaves with the tunnel's address (masquerade on `pia`).
  - Kill switch: table `51820` also has an "unreachable" fallback route, so if the tunnel is down, marked traffic fails instead of using the home connection. On top of that, the service may only use the `lo`, `pia` and `tailscale0` interfaces (`RestrictNetworkInterfaces`), which also blocks IPv6 leaks.
  - Its DNS lookups go to `127.0.0.2` (`pia-dns`, which itself asks through the tunnel), via a private `/etc/resolv.conf` (`/etc/pia-arr/resolv.conf`).
  - It starts after the tunnel and Tailscale. When the tunnel is rebuilt, `pia-client-refresh` restarts Prowlarr so it picks up the new interface.
- `pia-health` (every 5 minutes) clears the "indexer failed" back-off in Prowlarr's, Sonarr's, Radarr's and Lidarr's databases after the VPN recovers, so searches resume at once. It stops those four apps for a moment to do this. See [PIA VPN](pia-vpn.md).

Menu names inside Prowlarr come from the app, not from this repo.

## Hook it up

Set inside Prowlarr (Settings > Apps) and stored in its database:

- **Sonarr** `http://127.0.0.1:8989`, **Radarr** `http://127.0.0.1:7878`, **Lidarr** `http://127.0.0.1:8686`, each with that app's API key.
- The app profile id is `1`, and the sync categories must include `8000` (`docs/agents/lessons.md`, Oct 28; a profile id of 0 and missing categories broke the sync before).
- Check: in each of Sonarr, Radarr and Lidarr, Settings > Indexers lists the indexers Prowlarr pushed.

## Use it

1. **Open it.** `http://127.0.0.1:9696` on the desktop. Check: the Indexers page loads.
2. **Add an indexer.** Indexers > Add, pick the site, fill in what it asks, test, save. Why: Prowlarr then syncs it to the three apps. Check: the new indexer appears in Sonarr's indexer list within a minute or two.
3. **Search by hand.** The Search page queries every indexer at once. Check: results appear. If every indexer fails, the VPN is the usual cause.

## Start, stop, restart

Each asks for your password. Restarting Prowlarr also re-runs its VPN routing (`prowlarr-vpn-route` is tied to it).

```sh
sudo systemctl restart prowlarr.service
```

```sh
sudo systemctl stop prowlarr.service
```

```sh
sudo systemctl start prowlarr.service
```

Check:

```sh
systemctl is-active prowlarr.service prowlarr-vpn-route.service
```

Both should print `active`.

## Health and logs

```sh
systemctl status prowlarr.service --no-pager
```

```sh
curl -s http://127.0.0.1:9696/ping
```

An OK answer means it is up (`pia-health` uses the same page).

```sh
nixctl logs prowlarr
```

```sh
nixctl logs prowlarr-vpn-route
```

Check the VPN routing is in place:

```sh
ip rule show
```

Look for a line with `fwmark 0x7072 lookup 51820`.

```sh
ip route show table 51820
```

It should show a default route via `pia` and the `unreachable default` kill-switch line.

The firewall mark rules themselves need root to list:

```sh
sudo iptables -t mangle -S PROWLARR-VPN
```

## Turn it on or off for good

The line is `my.services.arr.prowlarr.enable = true;` in `hosts/nixos/default.nix`. With Prowlarr off, Sonarr, Radarr and Lidarr keep their last indexers but stop getting updates from it. `pia.nix` still adds settings to `prowlarr.service` while the VPN is on, so run `nixctl check` before pushing.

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

2. Flip it. Check: `git diff` shows one line.

```sh
nixctl disable services/arr/prowlarr
```

```sh
nixctl check
```

3. Commit and push.

```sh
git commit -am "disable prowlarr"
```

```sh
git push
```

4. Check:

```sh
gh run list --workflow check.yml --limit 3
```

Then `systemctl is-active prowlarr.service`.

## Change its settings

- **Indexers, apps, sync:** inside Prowlarr; saved in its database.
- **Port and firewall:** `modules/services/arr/prowlarr.nix`.
- **VPN routing and kill switch:** the `prowlarrVpnRoute` script and the `prowlarr` service block in `modules/network/pia.nix`. Do not add an IPv6 reject rule for this service; it hung the .NET indexers before (`docs/agents/lessons.md`).

Commit and push on `staging` after a `.nix` change.

## Troubleshooting

| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Every indexer "unavailable" | Tunnel down, so the kill switch blocks searches | `journalctl -u pia-health.service -n 20 --no-pager` | Usually fixes itself within 5 minutes. Otherwise see [PIA VPN](pia-vpn.md) |
| Indexers stay disabled after the VPN came back | Back-off timers in the databases | `journalctl -u pia-health.service -n 40 --no-pager` shows `clearing IndexerStatus` | Wait for the next `pia-health` run, or test each indexer in Prowlarr |
| Searches time out though the tunnel is up | Prowlarr started before the `pia` interface existed and kept an old interface index | `journalctl -u prowlarr.service -b --no-pager \| grep -i 'interface'` | `sudo systemctl restart prowlarr.service` |
| Page loads on the desktop but not from the phone | `tailscale0` did not exist when Prowlarr started | `systemctl is-active tailscaled.service` | `sudo systemctl restart prowlarr.service` |
| Chrome will not open the `ts.net` address | Chrome upgrades `http://*.ts.net` to HTTPS | `curl -s http://127.0.0.1:9696/ping` | Use the tailnet IP (`tailscale ip -4`) with `:9696` |
| `prowlarr-vpn-route` failed: cgroup not ready | Prowlarr was not running yet | `systemctl status prowlarr-vpn-route.service --no-pager` | `sudo systemctl restart prowlarr.service` |

## Remove it

1. Turn it off as above.
2. To delete the code: remove `modules/services/arr/prowlarr.nix`, its line in `hosts/nixos/default.nix`, and the Prowlarr parts of `modules/network/pia.nix` (the `prowlarr-vpn-route` service and scripts, the `prowlarr` service block, `prowlarr.service` in `pia-client-refresh`, and Prowlarr in `pia-health`). Run `nixctl check`, then commit and push.
3. What stays: `/var/lib/private/prowlarr` with the indexer list and logins. The indexers already copied into Sonarr, Radarr and Lidarr stay there.
4. To get it back: turn it on again; it reuses that folder.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
