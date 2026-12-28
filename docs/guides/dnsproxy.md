# DNS proxy (dnsproxy)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/network/dnsproxy.nix` · **Last checked:** 2026-12-06

dnsproxy is the desktop's own DNS resolver: every program asks it to turn a name like `github.com` into an address, and it sends that question to [AdGuard Home](adguard-home.md) on this same computer, which blocks ads. If AdGuard Home doesn't answer, dnsproxy asks Cloudflare itself, encrypted (DNS over TLS). Names on the tailnet (`*.taile9f484.ts.net`) go to Tailscale's MagicDNS instead, so `nixos.taile9f484.ts.net` and the other tailnet machines resolve.

## At a glance
| | |
|---|---|
| Address | none (local resolver, not on the network) |
| Local port | 127.0.0.1:53 (UDP and TCP) |
| Unit | `dnsproxy.service` |
| Config | `modules/network/dnsproxy.nix` (the NixOS module writes the running config from it) |
| Data | none |
| Secrets | none |

## How it's set up

Source: `modules/network/dnsproxy.nix`, plus `modules/network/tailscale.nix`, `modules/desktop/chrome.nix` and the README section "System configuration".

- `services.dnsproxy` listens on `127.0.0.1`, port `53`.
- Upstreams, in this order:
  - `[/taile9f484.ts.net/]100.100.100.100:53`: names under the tailnet zone go to MagicDNS. The zone is built from `my.tailnetHost` (`nixos.taile9f484.ts.net` in `hosts/nixos/default.nix`) with the first label dropped.
  - `127.0.0.3:53`: everything else goes to AdGuard Home.
- `fallback`: `tls://1.1.1.1` and `tls://1.0.0.1`, used only when AdGuard Home is stopped (at once) or stuck (after about 4 seconds, two tries of 2). No ad blocking then, but DNS keeps working. With `my.network.adguardhome.enable` off, these two are the upstreams, as they were before Dec 2026. Encrypted over TLS (port 853). The module comment says plain DNS is blocked for VPN sites, which is why it is encrypted.
- `networking.nameservers = [ "127.0.0.1" ]`, so `/etc/resolv.conf` points at this proxy.
- `networking.networkmanager.dns = "none"`, so NetworkManager does not overwrite the resolver with the router's DNS.
- The unit is ordered before `nss-lookup.target` and `NetworkManager-wait-online.service`, so anything that waits for "the network" also has DNS.
- Tailscale runs with `--accept-dns=false` (in `tailscale.nix`) so it never replaces this proxy.
- Chrome's "secure DNS" is forced off by policy (`modules/desktop/chrome.nix`, file `/etc/opt/chrome/policies/managed/dns.json`), so Chrome also uses this proxy. Without that, Chrome cannot resolve `nixos.taile9f484.ts.net`.
- Separate from this: the VPN module runs its own second copy of dnsproxy, `pia-dns.service`, on `127.0.0.2:53` for the torrent apps only (`modules/network/pia.nix`). This guide does not cover it.

## Hook it up

Nothing to hook up. Every program on the desktop already uses it through `/etc/resolv.conf`. Programs with their own DNS setting (Chrome's secure DNS is the known one) must be set to use the system resolver, or tailnet names will fail in them.

## Use it

You never talk to it directly. To check it answers:

1. Look up a normal internet name.
   Why: proves the encrypted upstream (1.1.1.1 over TLS) works.
   ```sh
   getent hosts github.com
   ```
   Check: it prints an IP address and the name. No output means the lookup failed.

2. Look up a tailnet name.
   Why: proves the MagicDNS forward for `taile9f484.ts.net` works.
   ```sh
   getent hosts nixos.taile9f484.ts.net
   ```
   Check: it prints a `100.x.x.x` address.

3. Confirm the system points at the proxy.
   ```sh
   cat /etc/resolv.conf
   ```
   Check: the file has `nameserver 127.0.0.1`.

## Start, stop, restart

These ask for your password (you are in the `wheel` group). Stopping it breaks name lookups for the whole desktop until you start it again.

```sh
sudo systemctl restart dnsproxy
```
```sh
sudo systemctl stop dnsproxy
```
```sh
sudo systemctl start dnsproxy
```
Check after any of them:
```sh
systemctl is-active dnsproxy
```
It should print `active`.

## Health and logs

```sh
systemctl status dnsproxy
```
```sh
systemctl is-active dnsproxy
```
```sh
ss -ltnu | grep '127.0.0.1:53 '
```
The `ss` line should show the proxy listening on `127.0.0.1:53` (UDP and TCP).
```sh
journalctl -u dnsproxy -b --no-pager -n 50
```
```sh
nixctl logs dnsproxy
```
From another tailnet device, the [journal gateway](journal-gateway-desktop.md) has these lines too.

## Turn it on or off for good

The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md); the `nixctl` commands are in [nixctl](nixctl.md).

The on/off line is `my.network.dnsproxy.enable = true;` in `hosts/nixos/default.nix`. Turning it off changes how the whole desktop finds names (see "Remove it" first).

1. Go to the repo on branch `staging`.
   Why: changes reach the desktop through staging, the GitHub check, and Comin.
   ```sh
   cd /etc/nixos
   git switch staging
   git pull
   ```
   Check: `git branch --show-current` prints `staging`.
2. Flip the line.
   ```sh
   nixctl disable network/dnsproxy
   ```
   (To turn it back on: `nixctl enable network/dnsproxy`.) `disable` deletes the line; `enable` adds it back.
   Check: `grep dnsproxy hosts/nixos/default.nix` shows the line gone (or back).
3. Check the config still builds.
   ```sh
   nixctl check
   ```
   Check: the last line is `RESULT: OK ...`.
4. Commit and push.
   ```sh
   git commit -am "dnsproxy: turn off"
   git push
   ```
   Why: `check.yml` builds it on the runner `nixos`, `promote` fast-forwards `main`, and Comin switches the desktop within about 60 seconds of that.
   Check: after a few minutes, `systemctl is-active dnsproxy` prints `inactive` (or `active` when turning on). `journalctl -u comin -n 20 --no-pager` shows the switch.

## Change its settings

All settings are in `modules/network/dnsproxy.nix` under `services.dnsproxy.settings`. Same flow as above: edit on `staging`, `nixctl check`, commit, push.

- Different encrypted upstream: change the two `tls://` lines here and the same two in `modules/network/adguardhome.nix` (for example to another DNS-over-TLS provider). Keep the `[/${tailnetZone}/]100.100.100.100:53` line first, or tailnet names stop resolving.
- The tailnet zone follows `my.tailnetHost` automatically; do not hard-code it.

## Troubleshooting

**Nothing on the internet loads, but IP addresses work**
- Cause: the proxy is down, or port 853 (DNS over TLS) is blocked on the network you are on.
- Check:
  ```sh
  systemctl is-active dnsproxy
  ```
  ```sh
  journalctl -u dnsproxy -b --no-pager -n 50
  ```
- Fix: if it is not active, `sudo systemctl restart dnsproxy`. If it is active and the log shows timeouts to `1.1.1.1:853`, the network is blocking DNS over TLS; change the upstreams (see "Change its settings").

**One site doesn't load on the desktop, others do**
- Cause: AdGuard Home blocks a name it needs.
- Fix: https://nixos.taile9f484.ts.net:3053, **Query log**, find it, **Unblock**. See [AdGuard Home](adguard-home.md).

**Internet names work, `*.taile9f484.ts.net` names do not**
- Cause: Tailscale is down, so MagicDNS at `100.100.100.100` does not answer.
- Check:
  ```sh
  tailscale status
  ```
- Fix: see [Tailscale](tailscale.md). Once Tailscale is connected, try `getent hosts nixos.taile9f484.ts.net` again.

**Tailnet names work in the terminal, not in Chrome**
- Cause: Chrome's secure DNS is on and bypasses the proxy.
- Check: open `chrome://policy` in Chrome (type it in the address bar) and look for `DnsOverHttpsMode` set to `off`.
  ```sh
  cat /etc/opt/chrome/policies/managed/dns.json
  ```
- Fix: the policy comes from `modules/desktop/chrome.nix` (`my.desktop.chrome.enable`). If the file is missing, that module is off.

**`/etc/resolv.conf` does not say `nameserver 127.0.0.1`**
- Cause: something other than this module is writing it.
- Check: `cat /etc/resolv.conf`.
- Fix: confirm `my.network.dnsproxy.enable = true;` in `hosts/nixos/default.nix`, then `nixctl status` to see if the running system is the latest.

## Remove it

Turn it off as above. That also removes `networking.nameservers = [ "127.0.0.1" ]` and `networkmanager.dns = "none"`, so NetworkManager goes back to handling DNS itself (what it then uses is NetworkManager's default, not confirmed from the config). Because Tailscale keeps `--accept-dns=false`, tailnet names would then stop resolving. No data is kept by this service. To get it back, `nixctl enable network/dnsproxy` and deploy.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
