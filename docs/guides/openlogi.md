# OpenLogi

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/desktop/openlogi.nix` · **Last checked:** 2026-12-06

OpenLogi is the local manager for the Logitech MX Master 4 mouse: it sets the extra buttons and gestures, and shows the Actions Ring overlay. It is a desktop app with a background agent that starts with your graphical session.

## At a glance
| | |
|---|---|
| Address | none (desktop app) |
| Local port | none |
| Unit | none set by this repo (the upstream module's `launchAtLogin` starts the agent at login; how it does that is not confirmed from the config) |
| Config | `modules/desktop/openlogi.nix`; OpenLogi's own `config.toml` in your home folder (exact path not confirmed from the config) |
| Data | none |
| Secrets | none |

## How it's set up

Sources: `modules/desktop/openlogi.nix`, `flake.nix`, `flake.lock`, README "System configuration", `docs/agents/nix-agent.md`.

- The package and NixOS module come from the flake input `openlogi` (GitHub `AprilNEA/OpenLogi`, folder `packaging`, pinned in `flake.lock` to rev `324acfed509924dc4214646d99c4645c8ec408be`). `flake.nix` imports `openlogi.nixosModules.default`. NixOS 26.11 has its own `programs.openlogi`; the module turns that one off (`disabledModules`), because it doesn't start the agent at login.
- `programs.openlogi.enable = true` installs the app and its udev rules.
- `launchAtLogin = true`: the agent starts with the graphical session.
- `boot.kernelModules = [ "uinput" ]`: OpenLogi's udev rule gives the logged-in user access to `/dev/uinput`, but only if the `uinput` module is loaded when that rule runs. Loading it at boot makes sure it is.
- The package is patched: `openlogi-overlay` (the Actions Ring) gets `libGL`, `wayland` and `vulkan-loader` on its library path. Without them it crashes with `NoWaylandLib` and the agent restarts it about once a minute.
- `docs/agents/nix-agent.md`: OpenLogi's `config.toml` is not managed by Home Manager (the program rewrites it), and OpenLogi was not the cause of the November pointer stutter.

## Hook it up

1. Turn the mouse on and connect it (Bolt receiver or Bluetooth).
   Why: OpenLogi only manages a mouse the desktop already sees.
   Check:
   ```sh
   ls /dev/input/by-id/ | grep -i logi
   ```
   A Logitech entry appears (names vary by receiver; not confirmed from the config).
2. Open OpenLogi from the app menu (Plasma launcher, bottom-left, search "OpenLogi").
   Check: the window shows the MX Master 4.

## Use it

1. Change a button: open the OpenLogi window, pick the button, pick an action. OpenLogi saves it to its `config.toml`.
   Check: press the button; the action happens.
2. Use the Actions Ring: press the button you assigned to it; the ring (`openlogi-overlay`) appears on screen.
3. See which OpenLogi programs are installed:
   ```sh
   ls /run/current-system/sw/bin | grep -i openlogi
   ```
   Check: you see `openlogi-overlay` and the other OpenLogi commands (the module comment names `openlogi-desktop` too).

## Start, stop, restart

No system unit. To restart it, quit OpenLogi from its tray icon (if it shows one) or log out and back in; `launchAtLogin` starts the agent again. To see whether it is running:
```sh
pgrep -af openlogi
```
Check: one line per running OpenLogi process (agent, overlay).

## Health and logs

```sh
pgrep -af openlogi
```
```sh
lsmod | grep uinput
```
```sh
ls -l /dev/uinput
```
```sh
systemctl --user list-units --all | grep -i openlogi
```
```sh
journalctl --user -b --no-pager | grep -i openlogi | tail -n 30
```
If the agent runs as a user service, the `systemctl --user` line shows it; if that prints nothing, it is started another way (autostart), which this repo does not confirm.

## Turn it on or off for good

The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md); the `nixctl` commands are in [nixctl](nixctl.md).

The line is `my.desktop.openlogi.enable = true;` in `hosts/nixos/default.nix`.

1. Go to the repo on `staging`.
   ```sh
   cd /etc/nixos
   git switch staging
   git pull
   ```
2. Flip the line.
   ```sh
   nixctl disable desktop/openlogi
   ```
   (Back on: `nixctl enable desktop/openlogi`.)
3. Check the config.
   ```sh
   nixctl check
   ```
   Check: `RESULT: OK`.
4. Commit and push.
   ```sh
   git commit -am "openlogi: turn off"
   git push
   ```
   Why: `check.yml` builds on runner `nixos`, `promote` moves `main`, Comin switches within about 60 seconds.
   Check: after a few minutes, `ls /run/current-system/sw/bin | grep -i openlogi` prints nothing (or the commands, when turning on). Log out and in for the agent to stop or start.

## Change its settings

- Buttons and gestures: in the OpenLogi window. They live in OpenLogi's own `config.toml`, not in the repo.
- Version: OpenLogi follows the `openlogi` flake input. On branch `staging` in `/etc/nixos`, update just that input:
  ```sh
  nix flake update openlogi
  ```
  Then commit `flake.lock` and push `staging` (same flow as "Turn it on or off for good"). Check: `git diff HEAD~1 -- flake.lock` shows a new `rev` under `openlogi`. (`nixctl update openlogi` also exists, but it applies the change on this machine directly instead of going through the GitHub check.)

## Troubleshooting

**The Actions Ring flickers or reappears about once a minute**
- Cause: `openlogi-overlay` cannot load its graphics libraries (`NoWaylandLib`), and the agent restarts it.
- Check:
  ```sh
  journalctl --user -b --no-pager | grep -i -E 'openlogi|NoWaylandLib' | tail -n 30
  ```
- Fix: the `postFixup` patch in `modules/desktop/openlogi.nix` adds those libraries. If an update changed the binary name or location, the patch needs updating there.

**Buttons do nothing**
- Cause: no access to `/dev/uinput` because `uinput` was not loaded when the udev rule ran, or the agent is not running.
- Check:
  ```sh
  lsmod | grep uinput
  ```
  ```sh
  pgrep -af openlogi
  ```
- Fix: if `uinput` is missing, `sudo modprobe uinput` (asks for your password), then log out and in. If the agent is missing, log out and in.

**Pointer stutters**
- Not OpenLogi, per `docs/agents/nix-agent.md`. Look elsewhere.

## Remove it

Turn it off as above. OpenLogi's `config.toml` in your home folder stays, so turning it back on restores your button settings. `uinput` stops loading at boot unless another module loads it ([RustDesk](rustdesk.md) also loads `uinput`).

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
