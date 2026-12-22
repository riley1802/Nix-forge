# NetworkManager

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/network/networkmanager.nix` · **Last checked:** 2026-12-06

NetworkManager brings up the desktop's wired (and any Wi-Fi) connection and keeps it up. It is what the network icon in the Plasma panel talks to. DNS is not its job here: [dnsproxy](dnsproxy.md) does that.

## At a glance
| | |
|---|---|
| Address | none |
| Local port | none |
| Unit | `NetworkManager.service` (also `NetworkManager-wait-online.service` at boot) |
| Config | `modules/network/networkmanager.nix`; DNS mode set in `modules/network/dnsproxy.nix` |
| Data | connection profiles (NetworkManager's own store; path not set by this repo) |
| Secrets | none in the repo (Wi-Fi passwords, if any, live in NetworkManager's own store) |

## How it's set up

Sources: `modules/network/networkmanager.nix`, `modules/network/dnsproxy.nix`, `modules/system/users.nix`, `modules/system/settings.nix`, `hosts/nixos/default.nix`, README "System configuration".

- `networking.networkmanager.enable = true`. Nothing else is set in this module.
- `networking.networkmanager.dns = "none"` comes from the dnsproxy module, so NetworkManager never writes the router's DNS into `/etc/resolv.conf`.
- `dnsproxy.service` starts before `NetworkManager-wait-online.service`, because the online check needs a working resolver.
- The home-network cable is `enp132s0` (`my.lanInterface`). Firewall rules for the home network name that interface.
- `rileyt` is in the `networkmanager` group (`modules/system/users.nix`), so you can change connections without `sudo`.
- The PIA VPN (`pia` interface) and Tailscale (`tailscale0`) are set up by their own modules, not as NetworkManager profiles in this repo.

## Hook it up

Nothing to hook up. The Plasma network icon (bottom-right of the panel, the system tray) and the `nmcli` command both talk to it.

## Use it

1. See which devices are connected.
   Why: the quickest "is the network up" check.
   ```sh
   nmcli device status
   ```
   Check: `enp132s0` shows `connected`.

2. See the saved connections.
   ```sh
   nmcli connection show
   ```
   Check: the wired profile is listed, with `enp132s0` in the DEVICE column when it is active.

3. See the overall state.
   ```sh
   nmcli general status
   ```
   Check: STATE is `connected` and CONNECTIVITY is `full`.

4. Reconnect the cable connection without unplugging it.
   Why: fixes a stuck DHCP lease or a link that came up wrong.
   ```sh
   nmcli device reapply enp132s0
   ```
   Check: `nmcli device status` shows `connected` again.

5. In the desktop: click the network icon in the system tray (bottom-right). It lists connections; right-click it for "Configure Network Connections".

## Start, stop, restart

These ask for your password. Stopping it drops the desktop off the network (Tailscale, Serve pages, Comin and the GitHub runner all lose their connection).

```sh
sudo systemctl restart NetworkManager
```
```sh
sudo systemctl stop NetworkManager
```
```sh
sudo systemctl start NetworkManager
```
Check:
```sh
systemctl is-active NetworkManager
```

## Health and logs

```sh
systemctl status NetworkManager
```
```sh
systemctl is-active NetworkManager
```
```sh
nmcli general status
```
```sh
journalctl -u NetworkManager -b --no-pager -n 50
```
```sh
nixctl logs NetworkManager
```
From another tailnet device: the [journal gateway](journal-gateway-desktop.md).

## Turn it on or off for good

The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md); the `nixctl` commands are in [nixctl](nixctl.md).

The line is `my.network.networkmanager.enable = true;` in `hosts/nixos/default.nix`. Do not turn it off unless something else is set up to bring up `enp132s0`; nothing in this repo does that.

1. Go to the repo on `staging`.
   ```sh
   cd /etc/nixos
   git switch staging
   git pull
   ```
   Check: `git branch --show-current` prints `staging`.
2. Flip the line.
   ```sh
   nixctl disable network/networkmanager
   ```
   (Back on: `nixctl enable network/networkmanager`.)
3. Check the config.
   ```sh
   nixctl check
   ```
   Check: `RESULT: OK`.
4. Commit and push.
   ```sh
   git commit -am "networkmanager: turn off"
   git push
   ```
   Why: `check.yml` builds on runner `nixos`, `promote` moves `main`, Comin switches the desktop within about 60 seconds.
   Check: `systemctl is-active NetworkManager`.

## Change its settings

Connection details (static IP, Wi-Fi networks) are not in the repo; set them with `nmcli` or the Plasma network settings, and NetworkManager saves them in its own store. NixOS options for NetworkManager go in `modules/network/networkmanager.nix`. Leave DNS alone: `dns = "none"` belongs to the dnsproxy module.

## Troubleshooting

**No network at all after boot**
- Cause: NetworkManager is not running, or the cable link is down.
- Check:
  ```sh
  systemctl is-active NetworkManager
  ```
  ```sh
  nmcli device status
  ```
- Fix: `sudo systemctl restart NetworkManager`. If `enp132s0` shows `unavailable`, check the cable.

**Connected, but names do not resolve**
- Cause: DNS, not NetworkManager.
- Check: `systemctl is-active dnsproxy`.
- Fix: see [dnsproxy](dnsproxy.md).

**Boot waits a long time on "network online"**
- Cause: `NetworkManager-wait-online.service` waits for a connection and a resolver.
- Check:
  ```sh
  systemctl status NetworkManager-wait-online
  ```
- Fix: look at its log (`journalctl -u NetworkManager-wait-online -b --no-pager`) and at `dnsproxy.service`.

## Remove it

Turn it off as above. Saved connection profiles stay on disk in NetworkManager's store, so turning it back on (`nixctl enable network/networkmanager`, deploy) restores them. Without it, the desktop has no network configuration in this repo.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
