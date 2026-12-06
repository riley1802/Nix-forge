# MX Bikes mods (mxb-install and mxb-mcp)

**Device:** Minty (`rileys-minty`, user `riley`) · **Installed by hand** · **Last checked:** 2026-12-06

MX Bikes runs through Steam with Proton on Minty. `mxb-install` is your repeatable mod installer, and `mxb-mcp` exposes the same installer as tools that a local model (Flint) can call.

## At a glance
| | |
|---|---|
| Game | Steam app 655500, last played Dec 4 |
| Mods folder | `~/.local/share/Steam/steamapps/compatdata/655500/pfx/drive_c/users/steamuser/Documents/PiBoSo/MX Bikes/mods` (18 GB: 282 bikes, 24 tracks, 15 tyre sets, 1 rider) |
| Installer | `~/.local/bin/mxb-install` → `python3 -I ~/mxb-installer/mxb_install.py`, version 1.0.0 |
| Installer state | `~/.local/share/mxb-installer` |
| MCP server | `mxb-mcp.service` (user unit) → `/usr/bin/python3 -I ~/mxb-installer/mxb_mcp.py`, 1.0.0, http://127.0.0.1:8897/mcp |
| Integrity file | `~/mxb-installer/SHA256SUMS` |

## Use the installer
Every subcommand: `doctor`, `check`, `apply`, `list`, `verify`, `uninstall`, `show`. Start with:
```sh
mxb-install --help
```
1. **Check the setup.** Why: confirms the game and mods folders, unrar and 7z, free space, and that the game isn't running.
   ```sh
   mxb-install doctor
   ```
2. **See what's installed.**
   ```sh
   mxb-install list
   ```
   Check: one line per install record (on Dec 6: RMX450SUPA installed, a test zip uninstalled).
3. **Install a mod.** Run `mxb-install check <zip>` first, then `mxb-install apply <zip>`, then `mxb-install verify` on the record. Close the game first. Run `mxb-install --help` for the exact arguments; they weren't recorded here.
4. **Remove a mod:** `mxb-install uninstall <record>`.

There's no `status` subcommand; `doctor` is the health check.

## mxb-mcp (for Flint)
Tools it offers: `get_installer_status`, `check_mod_source`, `install_mod_plan`, `verify_installed_mod`, `list_installed_mods`, `uninstall_mod`. Point an MCP-capable agent at `http://127.0.0.1:8897/mcp`. A plain `GET` returns 405; that's normal.
```sh
systemctl --user status mxb-mcp --no-pager
```
```sh
journalctl --user -u mxb-mcp -n 20 --no-pager
```
```sh
systemctl --user restart mxb-mcp
```

## Check the installer files
```sh
cd ~/mxb-installer && sha256sum -c SHA256SUMS
```
Check: every file `OK`.

## Troubleshooting
| Symptom | Cause | Fix |
|---|---|---|
| Install refuses | Game running | Close MX Bikes |
| Game crashes after a mod | Bad or conflicting mod | `mxb-install uninstall` the newest record |
| Flint can't see tools | `mxb-mcp` stopped | Restart it, check the journal |
| Game and model both slow | They share the GPU (~15-25 FPS and ~1.6 tok/s together in Nov tests) | Play or run the model, not both |

## Remove it
```sh
systemctl --user disable --now mxb-mcp
```
Then delete `~/.config/systemd/user/mxb-mcp.service`, `~/.local/bin/mxb-install`, `~/mxb-installer` and `~/.local/share/mxb-installer`. Installed mods stay in the mods folder.

## Tested
Ran read-only on Minty on Dec 6, 2026: `mxb-install --help`, `doctor`, `list`, `sha256sum -c`, `mxb-mcp` status, `is-enabled`, journal and MCP `tools/list`. Not run: `check`, `apply`, `verify`, `uninstall`, restart.
