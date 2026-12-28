# AdGuard Home

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/network/adguardhome.nix` · **Last checked:** 2026-12-28 (in virtual test machines; see [Tested](#tested))

AdGuard Home answers DNS lookups (turning a name like `github.com` into an address) for your phone, laptop and the rest of the house, and refuses the ones on its block lists. It takes over the job [Pi-hole](pi-hole.md) does on the Raspberry Pi, so the Pi is free to tinker with.

**Deploying it moves nobody.** Your devices keep using the Pi until you change the router and Tailscale, in [Switch over](#switch-over).

## At a glance
| | |
|---|---|
| Web page | https://nixos.taile9f484.ts.net:3053 (tailnet only, user `riley`) |
| Local port | 127.0.0.1:3053 |
| DNS at home | `192.168.50.101`, port 53 |
| DNS on Tailscale | `100.84.132.3`, port 53 |
| Unit | `adguardhome.service`; `adguardhome-login.service` (locks the page until you set a password) |
| Config | `modules/network/adguardhome.nix`; addresses in `hosts/nixos/default.nix` |
| Data | `/var/lib/private/AdGuardHome` (saved lists, your rules, the query log), root only |
| Secrets | `/var/lib/adguardhome-login/users.yaml`: a scrambled (bcrypt) copy of the page's password, root only, not in git. Set with `pkexec adguard-password` |
| Version | 1.0.2 from nixos-26.11 |

## How it's set up
Sources: `modules/network/adguardhome.nix`, `modules/network/dnsproxy.nix`, `hosts/nixos/default.nix`.

| Who asks | Where it goes | If AdGuard Home is down |
|---|---|---|
| Phone, laptop, TV at home | `192.168.50.101` | the router's DNS Server 2 |
| Phone or laptop away, over Tailscale | `100.84.132.3` | no DNS until you turn Tailscale off on that device |
| The desktop itself | [dnsproxy](dnsproxy.md) on `127.0.0.1`, which asks AdGuard Home on `127.0.0.3` | dnsproxy asks Cloudflare itself: no ad blocking, but it works |

- **Two programs, on purpose.** dnsproxy stays the desktop's own resolver, so a broken ad blocker can't stop the desktop from reaching GitHub for the fix.
- **Encrypted on the way out.** Lookups leave the house over TLS to Cloudflare (`1.1.1.1`, `1.0.0.1`), as the desktop's already did. Away from home, your phone's lookups travel inside Tailscale's encrypted tunnel. On your own Wi-Fi, between a device and the desktop, they are plain DNS, the same as with Pi-hole.
- **Tailnet names** (`*.taile9f484.ts.net`) go to Tailscale's MagicDNS.
- **Block lists:** StevenBlack hosts and OISD Big, the Pi-hole's two. Renewed every 24 hours and saved on disk, so they work after a reboot with no internet.
- **`router.home`** goes to `192.168.50.1`, as on Pi-hole.
- **Not on the public internet.** It listens on those addresses only (nothing on IPv6), the firewall opens port 53 on the home cable and `tailscale0` only, and AdGuard Home ignores anyone outside `192.168.50.0/24` and `100.64.0.0/10`. Never forward port 53 in the router.
- **Starts without Tailscale.** `net.ipv4.ip_nonlocal_bind = 1` lets it listen on the tailnet address before that address exists. Without it, a signed-out Tailscale would stop DNS for the house.
- **The VPN is separate.** The torrent apps keep their own resolver on `127.0.0.2` through the tunnel ([PIA VPN](pia-vpn.md)). They don't use AdGuard Home and don't show in its log.

### What Nix owns and what the page owns
| Change it in Nix (the page's change is undone at the next start) | Change it in the page (it stays) |
|---|---|
| Addresses and ports, upstream servers, who may ask, block lists, `router.home`, the password | Allow and block rules, per-device settings, blocked services, safe search, how long the log and statistics are kept, pausing protection |

This follows from `mutableSettings = true` in the [NixOS module](https://github.com/NixOS/nixpkgs/blob/nixos-26.11/nixos/modules/services/networking/adguardhome.nix): Nix's settings are merged over the saved file at every start.

## When the desktop is off
The Pi is always on; the desktop isn't guaranteed to be. DNS from AdGuard Home stops whenever the desktop is off, restarting or frozen. A deploy that changes AdGuard Home restarts it, which takes seconds. Other deploys don't touch it.

At home, the router's **DNS Server 2** decides what happens:

| DNS Server 2 | Desktop off | Desktop on |
|---|---|---|
| `94.140.14.14` (AdGuard's public server) | Internet works, ads still blocked, with AdGuard's own list | Some lookups go to it instead of yours: blocked by their list, unencrypted, not in your log, without your allow rules |
| `192.168.50.112` (Pi-hole stays on as a spare) | Internet works, ads still blocked | Both block. If the Pi is off too, a device that picked it waits, then asks the desktop |
| `1.1.1.1` (what the router had) | Internet works, no ad blocking | Some ads get through at any time |
| nothing | No websites load on any home device | All lookups go through the desktop |

A device doesn't treat DNS 2 as a spare. It may ask either one at any time, so a second server that doesn't block lets ads through while everything is working ([Pi-hole's FAQ](https://discourse.pi-hole.net/t/why-should-pi-hole-be-my-only-dns-server/3376)).

Tailscale can go further: with several global nameservers it may ask all of them at once and take the fastest answer ([Tailscale's docs](https://tailscale.com/docs/reference/dns-in-tailscale)). So in Tailscale, list only servers that block ads. With only the desktop there, turn Tailscale off on the phone while the desktop is down, and the phone uses its normal DNS.

## Switch over
Do it in this order and stop at any step; nothing breaks if you leave it halfway. The Pi isn't touched until step 8, so the way back is always to put its address back.

1. **Check it after the deploy.**
   Why: the desktop is the first one to use it, and it can fall back by itself.
   ```sh
   systemctl is-active adguardhome dnsproxy
   dig +short @192.168.50.101 doubleclick.net
   dig +short @192.168.50.101 github.com
   ```
   Check: `active` twice, then `0.0.0.0` (blocked), then a real address. The lists download on the first start; if the second line shows a real address, wait a minute. If it still does, use Troubleshooting.

2. **Set the page's password.**
   Why: the page is locked with a random password until you do.
   ```sh
   pkexec adguard-password
   ```
   Check: it says `Saved`. Open https://nixos.taile9f484.ts.net:3053 and sign in as `riley`.

3. **Copy your own Pi-hole rules, if you made any.**
   Why: only the two lists were moved. Rules you added by hand live on the Pi.
   Open http://192.168.50.112/admin, then **Domains**.
   Check: for each allowed domain there, add a line `@@||example.com^` in AdGuard Home under **Filters**, **Custom filtering rules**. A blocked one is `||example.com^`.

4. **Keep the desktop's home address fixed.**
   Why: every device will be told to ask `192.168.50.101`. If the router gave the desktop another address, DNS at home would stop. This repo can't see whether it is already reserved.
   First get the desktop's hardware address and check its current address:
   ```sh
   ip -br link show enp132s0; ip -4 -br address show enp132s0
   ```
   Check: the second line shows `192.168.50.101`. If it shows another address, stop: `lanAddress` in `hosts/nixos/default.nix` has to match first.
   Then open the router's page, http://192.168.50.1: **Advanced Settings**, **LAN**, **DHCP Server**, **Enable Manual Assignment: Yes**. Add the desktop with that hardware address and `192.168.50.101`, press **+**, then **Apply**.
   Check: the desktop is in the list on that page.

5. **Tell the home network.** Same page, **DNS Server 1**: `192.168.50.101`. **DNS Server 2**: `192.168.50.112` for the trial, so both block ads. **Apply**.
   Why: the router hands these to each device when it connects.
   Check: turn the phone's Wi-Fi off and on, with Tailscale off. Open a site. The phone's address shows up in AdGuard Home's **Query log**. Other devices move over when they reconnect or renew, within a day on the router's standard setting.

6. **Tell Tailscale.** Open https://login.tailscale.com/admin/dns. Under **Nameservers**: **Add nameserver**, **Custom**, `100.84.132.3`, **Save**. Then remove `100.96.188.54` (the Pi). Leave **Override DNS servers** on.
   Why: this is what makes the phone use it away from home.
   Check: phone on mobile data, Wi-Fi off, Tailscale on. Open a site; `100.88.62.74` shows up in the **Query log**.
   Nothing to change on the phone. Android's **Private DNS** stays **Off**.

7. **Use it for a week.** Then test the Pi being gone, without removing anything. On the Pi:
   ```sh
   pkexec systemctl stop pihole-FTL
   ```
   Check: the house and the phone work for a few days. If not, on the Pi: `pkexec systemctl start pihole-FTL`.

8. **Retire Pi-hole.** Set the router's **DNS Server 2** to your choice from the table above. Then, on the Pi, `pkexec systemctl disable --now pihole-FTL`, and deploy the change that takes the two Pi-hole checks, the bookmark and its guide out of this repo. Without that deploy the phone keeps getting "Pi-hole is not answering".
   Uninstalling (`pihole uninstall`) can wait; it is the only step that can't be undone.

## Go back to the Pi
Fastest first. Each works on its own.

1. **Home:** router, **LAN**, **DHCP Server**, **DNS Server 1**: `192.168.50.112`, **Apply**. Reconnect Wi-Fi on devices that can't wait.
2. **Tailscale:** https://login.tailscale.com/admin/dns, add `100.96.188.54`, remove `100.84.132.3`.
3. **If you had stopped Pi-hole**, on the Pi: `pkexec systemctl enable --now pihole-FTL`.
4. **Take it off the desktop:** only after 1 and 2. See [Turn it on or off for good](#turn-it-on-or-off-for-good). The desktop then uses dnsproxy with Cloudflare, exactly as before.

If the house has no DNS right now and you need the internet: use the phone on mobile data with Tailscale off. The router's page opens by address, so it works without DNS.

## Use it
1. **A site is broken.** Page, **Query log**, search for the site, press **Unblock** on the blocked line. It stays unblocked after restarts.
2. **Pause blocking.** Page, **Dashboard**, the menu beside the protection switch, pick a time. It turns itself back on.
3. **Stricter rules for one device.** Page, **Settings**, **Client settings**, **Add client**, with the device's address. At home and on Tailscale a device has two addresses; add both to one client.
4. **What did this device look up?** Page, **Query log**, search for its name or address. The log is kept 90 days on this desktop (AdGuard Home's default); change it under **Settings**, **General settings**.

## Start, stop, restart
Each asks for your password. While it is stopped, home devices use DNS Server 2 and the desktop uses Cloudflare.
```sh
pkexec systemctl restart adguardhome
```
```sh
pkexec systemctl stop adguardhome
```
```sh
pkexec systemctl start adguardhome
```
Check:
```sh
systemctl is-active adguardhome
```

## Health and logs
```sh
systemctl status adguardhome --no-pager
```
```sh
journalctl -u adguardhome -b -n 50 --no-pager
```
```sh
dig +short @192.168.50.101 doubleclick.net
```
Check: `0.0.0.0`. From the desktop's own view, `getent hosts github.com` prints an address.
```sh
ss -lntu 'sport = :53'
```
Check: `127.0.0.1` (dnsproxy), `127.0.0.2` (the VPN's), and AdGuard Home's three: `127.0.0.3`, `192.168.50.101`, `100.84.132.3`.

[What's running](whats-running.md) asks its page once a minute and tells your phone through ntfy when it stops. If the whole desktop is off, no message comes.

## Turn it on or off for good
**Move the router and Tailscale back to the Pi first**, or the house loses DNS. The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md).

1. Turn it off on `staging`.
   ```sh
   cd /etc/nixos && git switch staging && git pull
   ```
   ```sh
   nixctl disable network/adguardhome
   ```
   ```sh
   nixctl check
   ```
   Check: the last line is `RESULT: OK ...`.
2. Commit and push.
   ```sh
   git commit -am "adguardhome: turn off" && git push
   ```
   Check: once deployed, `systemctl is-active adguardhome` prints `inactive`, and `getent hosts github.com` still prints an address.

Back on: `nixctl enable network/adguardhome`. Your rules and the password are still there.

## Change its settings
Edit `modules/network/adguardhome.nix` on `staging`, `nixctl check`, commit, push.

- **Another block list:** add an entry to `filters` with a new `id`. A list added in the page disappears at the next restart.
- **Another upstream:** change the `tls://` lines there, and the same two in `modules/network/dnsproxy.nix`. Keep the tailnet line first.
- **A name of your own:** add to `rewrites`, like `router.home`.
- **The desktop's home address:** `lanAddress` in `hosts/nixos/default.nix`, the router's reservation and the router's DNS Server 1, all three together.
- **The password:** `pkexec adguard-password` again. No deploy.

## Troubleshooting
| Symptom | Cause | Fix |
|---|---|---|
| Nothing loads at home, addresses work | Desktop off, or AdGuard Home stopped | `systemctl is-active adguardhome` on the desktop; or [Go back to the Pi](#go-back-to-the-pi) |
| Phone has no internet away from home, fine with Tailscale off | The desktop is off or its Tailscale is down | Leave Tailscale off until it's back; on the desktop, `tailscale status` |
| Ads on one device only | It uses other DNS: Android **Private DNS** on, or the browser's "secure DNS" | Turn that off on the device |
| Ads now and then on every home device | The router's DNS Server 2 doesn't block | See [When the desktop is off](#when-the-desktop-is-off) |
| Ads on home devices, and `ip -6 -br address show enp132s0 scope global` prints an address | The home network has IPv6, and the router may hand out its own IPv6 DNS server | Router, **IPv6** page: turn off its DNS setting there. Not checked for your router |
| A guest on the guest Wi-Fi has no internet | The guest network can't reach the desktop | Keep a public DNS Server 2 |
| Nothing is blocked right after the first deploy | The lists didn't download; it tries again an hour later | `journalctl -u adguardhome -b --no-pager \| grep -i filter`, then **Filters**, **DNS blocklists**, **Check for updates** |
| Page says wrong password | None set yet, or forgotten | `pkexec adguard-password` |
| Page is locked for 15 minutes | 5 wrong passwords | Wait, or restart the service |

## Remove it
1. [Go back to the Pi](#go-back-to-the-pi), or point the router and Tailscale at another DNS server.
2. Turn it off as above. Its Tailscale route, Homepage card and phone alert go with it.
3. What stays: `/var/lib/private/AdGuardHome` and `/var/lib/adguardhome-login`. To wipe them:
   ```sh
   pkexec rm -r /var/lib/private/AdGuardHome /var/lib/adguardhome-login
   ```

## Where the facts come from
- NixOS module, version and merge behavior: [adguardhome.nix](https://github.com/NixOS/nixpkgs/blob/nixos-26.11/nixos/modules/services/networking/adguardhome.nix) at this repo's locked nixpkgs. It has no option for a password file, so `adguardhome.nix` here adds one.
- Settings and the bcrypt password: [AdGuard Home's configuration page](https://github.com/AdguardTeam/AdGuardHome/wiki/Configuration). The defaults (20 lookups a second, 90-day log, reading `/etc/hosts`) are from its 1.0.2 source.
- The desktop's fallback: [dnsproxy's options](https://github.com/AdguardTeam/dnsproxy#usage), `--fallback`.
- Allow-listing who may ask: [AdGuard, Running securely](https://adguard-dns.io/kb/adguard-home/running-securely/).
- Several DNS servers at once: [Tailscale, DNS](https://tailscale.com/docs/reference/dns-in-tailscale), and [Pi-hole's FAQ](https://discourse.pi-hole.net/t/why-should-pi-hole-be-my-only-dns-server/3376) for the router's second server.
- The admin console steps: [Tailscale, Block ads with a Raspberry Pi](https://tailscale.com/docs/solutions/block-ads-all-devices-anywhere-using-raspberry-pi).
- The router steps: [ASUS, assign an IP by hand](https://www.asus.com/support/faq/1000906/) and [ASUS, DHCP server](https://www.asus.com/support/faq/1011703/). Written for ASUS routers in general, not checked on the RT-BE58 Go.
- AdGuard's public servers: [AdGuard DNS](https://adguard-dns.io/en/public-dns.html).

## Tested
**Dec 28, 2026, in three virtual machines** (`checks/adguardhome.nix`, part of `nix flake check`): this desktop's real DNS modules, a phone, and a router that also plays the internet. All of these passed:

| Checked | Result |
|---|---|
| Phone at home, and phone over Tailscale | One name from each block list blocked; a normal name, `router.home` and tailnet names resolve |
| The desktop itself | Same, through dnsproxy |
| Starts before Tailscale has an address, then answers on it | Yes, with no restart |
| AdGuard Home stopped, or frozen | The desktop still resolves, without ad blocking. Frozen: about 4 seconds for a lookup |
| AdGuard Home crashed | Back by itself |
| Reboot with the internet down | Still blocks, from the saved lists |
| A network that is neither home nor the tailnet | No answer |
| The page before a password is set, and with a wrong one | Locked |
| An allow rule made in the page, after a restart | Still there; an upstream changed in the page is put back |
| 150 lookups at once from one device | All answered |
| AdGuard Home turned off in Nix | The desktop works as before, port 53 closed at home |

**Also done:** the two real lists loaded into AdGuard Home 1.0.2 outside the virtual machines: 86,062 and 219,013 rules, about 80 MB of memory, `doubleclick.net` blocked. OISD's came from its GitHub copy, because `big.oisd.nl` couldn't be reached from there. The desktop's full config evaluates, and the units, firewall script and Homepage package it changes build.

**Not tested:** anything on the real desktop, router, phone, Tailscale or Pi. In the test, MagicDNS and Cloudflare were stand-ins, and the VPN and Podman weren't running. Not known from here: whether the router already reserves `192.168.50.101`, whether your home network has IPv6, what Tailscale's DNS page holds today, and whether you made rules of your own on Pi-hole. Steps 3, 4 and 6 above check three of those; the IPv6 one is in Troubleshooting.
