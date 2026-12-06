# Strata Terminal

**Device:** Minty · **Installed by hand** · **Last checked:** 2026-12-06

Strata Terminal is the desktop app from the Strata project, separate from [PolyStrata](polystrata.md) (the server you use). It's off.

## At a glance
| | |
|---|---|
| Command | `~/.local/bin/strata` → `~/.local/share/strata/terminal/0.1.75.1/bin/strata` (0.2.28); 0.1.74.4 also kept |
| Config | `~/.config/strata` (launch-presets, profiles, settings.json) |
| Data | `~/.local/share/strata/Strata-data` (22 GB Qwen4 pack); 25 GB total |
| AppImage (not installed) | `~/Downloads/Strata-0.2.27-linux-x86_64.AppImage` |

## Use it
```sh
strata --version
```
Run `strata --help` for its commands. Don't run it while PolyStrata has a model loaded: both want the GPU and RAM, and its launcher was closed by the memory problem on Dec 5. Unload PolyStrata first (`curl -X POST -H "Authorization: Bearer $(cat ~/.config/polystrata/api-key)" http://127.0.0.1:8090/unload`).

## Start, stop
No service. Close the app or `pkill -f strata/terminal`.

## Remove it (frees 25 GB)
Delete `~/.local/share/strata`, `~/.config/strata` and `~/.local/bin/strata`. PolyStrata keeps working: it lives in `~/polystrata`.

## Tested
Ran read-only on Minty on Dec 6, 2026: `strata --version`, process check (not running). Not run: launching it.
