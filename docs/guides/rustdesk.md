# RustDesk

**Devices:** NixOS desktop (`nixos`), Minty · **Module:** `modules/desktop/rustdesk.nix` (desktop) · **Last checked:** 2026-12-06

RustDesk is remote desktop: from the phone (Android RustDesk app) you see and control the desktop's screen. The desktop is the host, reached directly over the tailnet on port 21118, with no RustDesk relay server in between.

## At a glance
| | |
|---|---|
| Address | `100.84.132.3` (desktop's tailnet IP), direct-access port 21118 (tailnet only) |
| Local port | 21118 (accepted on `tailscale0` only) |
| Unit | `rustdesk-direct-access-seed.service` (one-time settings); the host itself starts from `/etc/xdg/autostart/rustdesk.desktop` at Plasma login |
| Config | `modules/desktop/rustdesk.nix`; `~/.config/rustdesk/RustDesk2.toml` |
| Data | `~/.config/rustdesk/` |
| Secrets | none in the repo (the RustDesk password is set in the app and not confirmed from the config) |

## Desktop

### How it's set up

Sources: `modules/desktop/rustdesk.nix`, `modules/system/overlays.nix`, README "RustDesk" and "System configuration".

- Package `rustdesk-flutter` 1.5.0 from the unstable pin: the Wayland Flutter client. The plain `rustdesk` package is the old Sciter client and must not be used on Plasma Wayland.
- The module refuses to build unless Tailscale is on ("desktop/rustdesk needs network/tailscale").
- Firewall: TCP 21118 open on `tailscale0` only. Not on the home network or the VPN.
- `rustdesk-direct-access-seed.service` runs once at boot, as `rileyt`, before the login screen. It makes sure `~/.config/rustdesk/RustDesk2.toml` has, under `[options]`:
  ```text
  direct-server = 'Y'
  direct-access-port = '21118'
  ```
  It only adds missing keys; it never changes other settings.
- Autostart: `/etc/xdg/autostart/rustdesk.desktop` runs `rustdesk --service` when Plasma starts (`OnlyShowIn=KDE`, after the panel). So RustDesk runs only while you are logged in to Plasma.
- Input control: the `uinput` kernel module loads at boot, `/dev/uinput` is group `input` mode 0660, and `rileyt` is in `input`.
- Screen capture on Wayland: sudo keeps `GST_PLUGIN_SYSTEM_PATH_1_0` for `rileyt`, because RustDesk starts its capture process through `sudo -u $USER -- env ...` and sudo would otherwise drop the variable that finds `pipewiresrc`.

### Hook it up

1. Make sure the phone is on the tailnet.
   Why: port 21118 is only open on `tailscale0`.
   On the phone, open the Tailscale app and connect.
   Check (on the desktop):
   ```sh
   tailscale status
   ```
   The phone is listed and not `offline`.

2. Set a permanent password in RustDesk on the desktop.
   Why: you need it to connect from the phone; it is not in the repo.
   Open RustDesk from the app menu, then its settings (the menu next to your ID), Security, and set a permanent password. Exact menu names depend on the RustDesk version (not confirmed from the config).
   Check: the setting is saved; the password is not shown again.

3. Connect from the phone.
   In the RustDesk Android app, type `100.84.132.3` in the remote ID box and connect (RustDesk's direct IP access; if it does not connect, try `100.84.132.3:21118`). Enter the password from step 2.
   Check: the desktop screen appears. Plasma may show a screen-sharing prompt on the desktop the first time; accept it there.

### Use it

- Control: tap to click, drag to move; the RustDesk app's toolbar has the keyboard and special keys.
- Check that the host is running before you leave the desk:
  ```sh
  pgrep -af rustdesk
  ```
  Check: a `rustdesk --service` line (and its helpers).
- Check the direct-access settings:
  ```sh
  grep -E 'direct-server|direct-access-port' ~/.config/rustdesk/RustDesk2.toml
  ```
  Check: `direct-server = 'Y'` and `direct-access-port = '21118'`.

### Start, stop, restart

The host is a desktop autostart, not a system service.
- Restart: quit RustDesk (from its tray icon or window), then start it again:
  ```sh
  rustdesk --service &
  ```
  Or log out and back in.
- Stop until the next login:
  ```sh
  pkill -f 'rustdesk --service'
  ```
- Re-run the settings seed (asks for your password):
  ```sh
  sudo systemctl restart rustdesk-direct-access-seed
  ```

### Health and logs

```sh
pgrep -af rustdesk
```
```sh
ss -ltn | grep ':21118 '
```
```sh
grep -E 'direct-server|direct-access-port' ~/.config/rustdesk/RustDesk2.toml
```
```sh
systemctl status rustdesk-direct-access-seed
```
```sh
lsmod | grep uinput
```
```sh
ls -l /dev/uinput
```
```sh
id -nG
```
`id -nG` should include `input`. RustDesk's own log location is not set by this repo (not confirmed from the config); for the session:
```sh
journalctl --user -b --no-pager | grep -i rustdesk | tail -n 30
```

### Turn it on or off for good

The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md); the `nixctl` commands are in [nixctl](nixctl.md).

The line is `my.desktop.rustdesk.enable = true;` in `hosts/nixos/default.nix`.

1. Go to the repo on `staging`.
   ```sh
   cd /etc/nixos
   git switch staging
   git pull
   ```
2. Flip the line.
   ```sh
   nixctl disable desktop/rustdesk
   ```
   (Back on: `nixctl enable desktop/rustdesk`; needs Tailscale on.)
3. Check the config.
   ```sh
   nixctl check
   ```
4. Commit and push.
   ```sh
   git commit -am "rustdesk: turn off"
   git push
   ```
   Why: `check.yml` builds on runner `nixos`, `promote` moves `main`, Comin switches within about 60 seconds.
   Check: `command -v rustdesk` prints nothing after the switch (or a path when turning on). Log out and in so the autostart change applies.

### Change its settings

- Port or direct access: the `required` block in the seed script and the `allowedTCPPorts = [ 21118 ]` line in `modules/desktop/rustdesk.nix` must match. The seed only adds missing keys, so to change an existing value also edit `~/.config/rustdesk/RustDesk2.toml` (with RustDesk closed).
- Password, quality, permissions: in the RustDesk app; saved in `~/.config/rustdesk/`.

### Troubleshooting

**The phone cannot connect**
- Cause: the phone is off the tailnet, RustDesk is not running (you are logged out of Plasma), or direct access is off.
- Check:
  ```sh
  pgrep -af rustdesk
  ```
  ```sh
  ss -ltn | grep ':21118 '
  ```
  ```sh
  grep -E 'direct-server|direct-access-port' ~/.config/rustdesk/RustDesk2.toml
  ```
- Fix: log in to Plasma; connect the phone to Tailscale; if the settings are missing, `sudo systemctl restart rustdesk-direct-access-seed`, then restart RustDesk.

**Connected, but the screen is black**
- Cause: Wayland capture cannot load `pipewiresrc` (the sudo `env_keep` line missing), or the screen-sharing prompt on the desktop was not accepted.
- Check:
  ```sh
  sudo -l -U rileyt | grep GST_PLUGIN
  ```
- Fix: accept the prompt on the desktop. If the `env_keep` line is missing, the running system is not the latest; check `nixctl status`.

**Screen shows, but taps and keys do nothing**
- Cause: no access to `/dev/uinput`.
- Check: `lsmod | grep uinput`, `ls -l /dev/uinput`, `id -nG`.
- Fix: if `input` is missing from `id -nG`, log out and back in (new groups apply at login).

### Remove it

Turn it off as above. `~/.config/rustdesk/` stays, so your password and ID come back when you turn it on again.

## Minty

Minty runs RustDesk 1.5.3 as a system service, `rustdesk.service` (`/usr/bin/rustdesk --service`). Config `~/.config/rustdesk/` (`RustDesk.toml`, `RustDesk2.toml`). It doesn't accept direct TCP connections: no listening port, it connects out to RustDesk's relay instead. Its log shows the `rustdesk --server` helper restarting about hourly, which is normal.

```sh
systemctl status rustdesk --no-pager
```

```sh
journalctl -u rustdesk -n 15 --no-pager
```

Both ran on Dec 6, 2026. Restart (not run):

```sh
sudo systemctl restart rustdesk
```

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
