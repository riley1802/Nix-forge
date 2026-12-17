# Firewall

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/network/firewall.nix` · **Last checked:** 2026-12-06

The NixOS firewall decides which network ports other devices may reach on the desktop. This module adds one rule on top of it: no port range is ever opened on every network at once, so each service has to open its own port on the one network it needs (usually the tailnet).

## At a glance
| | |
|---|---|
| Address | none (it filters traffic, it has no page) |
| Local port | none |
| Unit | `firewall.service` |
| Config | `modules/network/firewall.nix`, plus the `networking.firewall.interfaces.*` lines in each service module |
| Data | none |
| Secrets | none |

## How it's set up

Sources: `modules/network/firewall.nix`, the README section "System configuration" ("The NixOS firewall stays enabled"), and each module listed in the table below.

- The firewall itself is on (README). This module forces `networking.firewall.allowedTCPPortRanges` and `allowedUDPPortRanges` to empty with `lib.mkForce`, so a module default can never open a range on every interface.
- Each service opens its own port on a named interface instead:
  - `tailscale0`: the tailnet (your phone, Minty and other Tailscale devices).
  - `enp132s0`: the home network cable (`my.lanInterface` in `hosts/nixos/default.nix`).
  - `pia`: the Private Internet Access VPN tunnel.
- `modules/network/pia.nix` sets `networking.firewall.checkReversePath = "loose"`, because torrent replies come back through `pia` while normal traffic uses the router.

Ports open right now (from the modules that are on in `hosts/nixos/default.nix`):

| Interface | Port | Protocol | For | Module |
|---|---|---|---|---|
| tailscale0 | 22 | TCP | SSH | `network/openssh.nix` |
| tailscale0 | 21118 | TCP | RustDesk direct access | `apps/rustdesk.nix` |
| tailscale0 | 2283 | TCP | Immich | `services/immich.nix` |
| tailscale0 | 5678 | TCP | n8n | `services/n8n.nix` |
| tailscale0 | 2586 | TCP | ntfy | `services/ntfy.nix` |
| tailscale0 | 3001 | TCP | Uptime Kuma | `services/uptime-kuma.nix` |
| tailscale0 | 3000 | TCP | Grafana | `infra/grafana.nix` |
| tailscale0 | 11011 | TCP | Cleanuparr | `services/arr/cleanuparr.nix` |
| tailscale0 | 8096 | TCP | Jellyfin | `services/arr/jellyfin.nix` |
| tailscale0 | 5055 | TCP | Seerr | `services/arr/seerr.nix` |
| tailscale0 | 6767 | TCP | Bazarr | `services/arr/bazarr.nix` |
| tailscale0 | 7878 | TCP | Radarr | `services/arr/radarr.nix` |
| tailscale0 | 8080 | TCP | qBittorrent web page | `services/arr/qbittorrent.nix` |
| tailscale0 | 8686 | TCP | Lidarr | `services/arr/lidarr.nix` |
| tailscale0 | 8989 | TCP | Sonarr | `services/arr/sonarr.nix` |
| tailscale0 | 9696 | TCP | Prowlarr | `services/arr/prowlarr.nix` |
| tailscale0 | 8086 | TCP | Cassini Harrier embeddings | `services/cassini-knowledge.nix` |
| tailscale0 | 8110 | TCP | Cassini Qwen3 reranker | `services/cassini-knowledge.nix` |
| enp132s0 | 1714–1764 | TCP and UDP | KDE Connect | `desktop/kdeconnect.nix` |
| enp132s0 | 8096 | TCP | Jellyfin on home Wi-Fi | `services/arr/jellyfin.nix` |
| pia | the forwarded torrent port | TCP and UDP | qBittorrent | `network/pia.nix` (added at run time) |

Notes:
- Ports 8112 (MiniCPM-OCR recognition) and 8113 (parse API) are in `services/minicpm-ocr` and `network/tailscale.nix` but stay off while `my.services.minicpm-ocr.enable` is false. When it is on, both open on `tailscale0` only.
- Port 8083 (Spark) opens on `tailscale0` only while `my.services.spark.enable` is true. It is off now.
- The torrent port is not fixed. `pia.nix` asks PIA for a forwarded port and adds a rule to the `nixos-fw` chain with the comment `pia-port-forward-tcp` / `pia-port-forward-udp`, on interface `pia` only.
- Vaultwarden (8222), FreshRSS (8095), Portainer (9443), the Cassini hub (8443), Nod (4310), SearXNG (8888) and Crawl4AI (11235) add no firewall line in their modules. They are reached through Tailscale Serve (see [Tailscale](tailscale.md)).

## Hook it up

Nothing to connect. It applies to every network the desktop is on.

## Use it

Everyday tasks:

1. See which ports are open.
   Why: to confirm a service is (or is not) reachable from a network.
   ```sh
   sudo nft list chain ip filter nixos-fw
   ```
   This asks for your password. The chain name `nixos-fw` in table `ip filter` is the one `pia.nix` adds its rules to.
   Check: you see lines like `iifname "tailscale0" tcp dport 22 ... accept`.

2. See what is listening on the desktop (open or not).
   ```sh
   ss -ltn
   ```
   Check: a service listening on `127.0.0.1:PORT` is reachable only from this computer, whatever the firewall says. One on `0.0.0.0` or `*` relies on the firewall.

3. Open a new port for a service (only on the tailnet).
   Why: each service opens its own port, never a global range.
   Add this inside that service's module, in its `config = lib.mkIf cfg.enable { ... }` block:
   ```nix
   networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 1234 ];
   ```
   Then deploy as in "Turn it on or off for good". Check: `sudo nft list chain ip filter nixos-fw` shows `tailscale0` and `1234`.

## Start, stop, restart

These ask for your password. Stopping it leaves every listening port open to every network; only do it briefly to test.

```sh
sudo systemctl restart firewall
```
```sh
sudo systemctl stop firewall
```
```sh
sudo systemctl start firewall
```
Check:
```sh
systemctl is-active firewall
```
It should print `active`. Note that restarting the firewall drops the run-time PIA torrent rule until `pia.nix` adds it again (not confirmed from the config when that happens; check with the `nft` command above).

## Health and logs

```sh
systemctl status firewall
```
```sh
systemctl is-active firewall
```
```sh
journalctl -u firewall -b --no-pager -n 50
```
```sh
nixctl logs firewall
```

## Turn it on or off for good

The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md); the `nixctl` commands are in [nixctl](nixctl.md).

The on/off line is `my.network.firewall.enable = true;` in `hosts/nixos/default.nix`. This line only controls the "no global ranges" rule. The NixOS firewall stays on either way.

1. Go to the repo on branch `staging`.
   ```sh
   cd /etc/nixos
   git switch staging
   git pull
   ```
   Check: `git branch --show-current` prints `staging`.
2. Flip the line.
   ```sh
   nixctl disable network/firewall
   ```
   (Back on: `nixctl enable network/firewall`.)
   Check: `grep network.firewall hosts/nixos/default.nix`.
3. Check the config.
   ```sh
   nixctl check
   ```
   Check: `RESULT: OK`.
4. Commit and push.
   ```sh
   git commit -am "firewall: turn off global-range guard"
   git push
   ```
   Why: `check.yml` builds on the runner `nixos`, `promote` moves `main`, Comin switches the desktop within about 60 seconds.
   Check: `sudo nft list chain ip filter nixos-fw` after a few minutes. With the guard off, any module default that sets a global range can open it on every interface. The module comment names KDE Connect, Jellyfin and the tailnet services as the ones it guards; which default would open is not confirmed from the config.

## Change its settings

- To open or close a port: edit the `networking.firewall.interfaces.<interface>.allowedTCPPorts` (or `allowedUDPPorts`, `allowedTCPPortRanges`) line in the service's own module. Do not add ports in `firewall.nix`.
- Never set `openFirewall = true` on a service: that NixOS option opens the port on every interface (see the comment in `modules/network/openssh.nix`).
- Podman containers skip the NixOS firewall, so every container must publish on `127.0.0.1` (README "System configuration"; the build fails otherwise).

## Troubleshooting

**A service works on the desktop but not from the phone over Tailscale**
- Cause: its port is not open on `tailscale0`, or it is only reachable through Tailscale Serve on a different port.
- Check:
  ```sh
  sudo nft list chain ip filter nixos-fw
  ```
  ```sh
  tailscale serve status
  ```
- Fix: if the service uses Serve, use the `https://nixos.taile9f484.ts.net:PORT` address from [Tailscale](tailscale.md). Otherwise add the port on `tailscale0` in its module.

**KDE Connect cannot find the phone**
- Cause: the phone is not on the home network (1714–1764 are open on `enp132s0` only, not on Tailscale).
- Check: `sudo nft list chain ip filter nixos-fw` shows `enp132s0` with 1714–1764.
- Fix: put the phone on home Wi-Fi. See [KDE Connect](kde-connect.md).

**Torrents show as not connectable**
- Cause: the PIA forwarded-port rule is missing (for example after a firewall restart).
- Check:
  ```sh
  sudo nft list chain ip filter nixos-fw
  ```
  Look for a `pia-port-forward` comment.
- Fix: see the VPN section of the README; the rule comes from `modules/network/pia.nix`.

## Remove it

Turning the module off removes only the "no global ranges" guard; the NixOS firewall and every per-interface rule stay. There is no data. To get the guard back, `nixctl enable network/firewall` and deploy.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
