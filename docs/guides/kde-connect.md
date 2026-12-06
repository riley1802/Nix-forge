# KDE Connect

**Devices:** NixOS desktop (`nixos`), Minty, Raspberry Pi, Phone (Z Fold 7) · **Module:** `modules/desktop/kdeconnect.nix` (desktop) · **Last checked:** 2026-12-06

KDE Connect links the phone and the desktop: notifications, texts (SMS), clipboard sharing, file sending and media controls. On the desktop it works only on the home network, not over Tailscale.

## At a glance
| | |
|---|---|
| Address | none (devices find each other on the home network) |
| Local port | 1714–1764 TCP and UDP, accepted on `enp132s0` (home network) only |
| Unit | none set by this repo (the daemon `kdeconnectd` starts with the desktop session) |
| Config | `modules/desktop/kdeconnect.nix`; pairing and plugin settings in KDE Connect's own files in your home folder (path not confirmed from the config) |
| Data | files received from the phone (download folder set in the app) |
| Secrets | none in the repo (pairing keys are made by KDE Connect) |

## Desktop

### How it's set up

Sources: `modules/desktop/kdeconnect.nix`, `modules/network/firewall.nix`, `hosts/nixos/default.nix`, README "System configuration".

- `programs.kdeconnect.enable = true`. The package autostarts `kdeconnectd` with the desktop session.
- Plasma draws its own KDE Connect tray icon. The extra indicator (`org.kde.kdeconnect.nonplasma.desktop`) is installed only when the Cinnamon module is on, and Cinnamon is off.
- Firewall: TCP and UDP 1714–1764 open on `my.lanInterface` = `enp132s0` (the home network cable) only. Not on `tailscale0` or the VPN, so the phone must be on the home Wi-Fi.
- `modules/network/firewall.nix` keeps the global port ranges empty, so this range never opens on every interface.

### Hook it up

1. Put the phone on the home Wi-Fi.
   Why: the desktop accepts KDE Connect only on the home network.
   Check: the phone's Wi-Fi shows the home network (not mobile data).

2. Make sure the desktop side is running.
   ```sh
   pgrep -af kdeconnectd
   ```
   Check: one `kdeconnectd` line.

3. Pair.
   Open the KDE Connect app on the phone; the desktop (`nixos`) should appear in its list. Tap it and "Request pairing". Accept the prompt that pops up on the desktop (or click the KDE Connect icon in the system tray, bottom-right, and accept there).
   Check:
   ```sh
   kdeconnect-cli --list-devices
   ```
   The phone shows as `paired and reachable`.

4. Give the phone app its permissions (notifications access, SMS, files) when it asks. Which features work depends on those Android permissions.

### Use it

1. List devices and their state.
   ```sh
   kdeconnect-cli --list-devices
   ```
2. Send a file to the phone.
   ```sh
   kdeconnect-cli -n "PHONE NAME" --share ~/somefile
   ```
   Use the name exactly as `--list-devices` shows it. Check: the phone shows the received file.
3. Ring the phone to find it.
   ```sh
   kdeconnect-cli -n "PHONE NAME" --ring
   ```
4. In the desktop: click the KDE Connect icon in the system tray for battery, notifications, SMS and "Send file". Plasma's System Settings has a "KDE Connect" page for plugins (which features are on).

### Start, stop, restart

There is no system service. To restart the daemon:
```sh
kquitapp6 kdeconnectd
```
Then start it again:
```sh
kdeconnectd &
```
Or log out and back in. (`kquitapp6` is the Plasma 6 helper; if it is missing, use `pkill kdeconnectd`.)

### Health and logs

```sh
pgrep -af kdeconnectd
```
```sh
kdeconnect-cli --list-devices
```
```sh
kdeconnect-cli --list-available
```
```sh
journalctl --user -b --no-pager | grep -i kdeconnect | tail -n 30
```
The firewall rule (asks for your password):
```sh
sudo nft list chain ip filter nixos-fw
```
Look for `enp132s0` with ports 1714–1764.

### Turn it on or off for good

The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md); the `nixctl` commands are in [nixctl](nixctl.md).

The line is `my.desktop.kdeconnect.enable = true;` in `hosts/nixos/default.nix`.

1. Go to the repo on `staging`.
   ```sh
   cd /etc/nixos
   git switch staging
   git pull
   ```
2. Flip the line.
   ```sh
   nixctl disable desktop/kdeconnect
   ```
   (Back on: `nixctl enable desktop/kdeconnect`.)
3. Check the config.
   ```sh
   nixctl check
   ```
4. Commit and push.
   ```sh
   git commit -am "kdeconnect: turn off"
   git push
   ```
   Why: `check.yml` builds on runner `nixos`, `promote` moves `main`, Comin switches within about 60 seconds.
   Check: `command -v kdeconnect-cli` prints nothing after the switch (or a path when turning on). Log out and in to stop or start the daemon.

### Change its settings

- Features (notifications, clipboard, SMS, run commands): in the app on the phone and in Plasma's System Settings, KDE Connect page. Not in the repo.
- Network: the port range and interface are in `modules/desktop/kdeconnect.nix`. If the desktop ever moves to a different network card, change `my.lanInterface` in `hosts/nixos/default.nix`, not this module.

### Troubleshooting

**The phone does not see the desktop (or the other way round)**
- Cause: the phone is not on the home Wi-Fi (Tailscale is not enough), or `kdeconnectd` is not running.
- Check:
  ```sh
  pgrep -af kdeconnectd
  ```
  ```sh
  kdeconnect-cli --list-available
  ```
- Fix: connect the phone to home Wi-Fi; restart the daemon; in the phone app, pull down to refresh, or add the desktop by its home-network IP (the app's "Add devices by IP"; the desktop's LAN address is not set in this repo, see `ip -4 addr show enp132s0`).

**Paired, but `reachable` is missing**
- Cause: the phone left the home Wi-Fi or its app was put to sleep by Android battery saving.
- Fix: open the KDE Connect app on the phone; allow it to run in the background in Android settings.

**Worked before, stopped after a network change**
- Cause: the home network interface name changed, so the firewall opens the ports on the wrong interface.
- Check:
  ```sh
  ip -br link
  ```
  The home cable should be `enp132s0`.
- Fix: set `my.lanInterface` in `hosts/nixos/default.nix` to the new name and deploy.

### Remove it

Turn it off as above. Pairing data stays in your home folder, so turning it back on keeps the phone paired.

## Minty

Minty runs KDE Connect 23.08.5. `kdeconnectd` starts at login from `/etc/xdg/autostart` and listens on port 1716 on every address. Config and its pairing key and certificate: `~/.config/kdeconnect/`. On Dec 6 it was paired with the Galaxy Z Fold7, the Pi and the desktop.

```sh
kdeconnect-cli -l
```

That ran on Dec 6, 2026 and listed all three. If pairing gets stuck, log out of Minty and back in; that restarts `kdeconnectd`.

## Raspberry Pi

The Pi also runs KDE Connect (installed with apt), listening on port 1716, paired with Minty, the desktop and the phone.

```sh
kdeconnect-cli -l
```

That ran on the Pi on Dec 6, 2026 and listed all three.

## Phone (Z Fold 7)

The phone uses the KDE Connect Android app. Open it to see paired devices, send files, or share the clipboard. It pairs only on the home network (the desktop opens KDE Connect's ports only on its wired interface). Desktop, Minty and Pi were all paired on Dec 6.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
