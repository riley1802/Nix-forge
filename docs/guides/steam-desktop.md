# Steam

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/gaming/steam.nix` · **Last checked:** 2026-12-06

Steam is installed from Nix. Games, Workshop files, Proton prefixes and Wallpaper Engine live in `/games/steam-library` on the root disk, so a rebuild or reboot never deletes them.

## At a glance
| | |
|---|---|
| Address | none (desktop app) |
| Local port | none opened by this module |
| Unit | none (folders are made by systemd-tmpfiles at boot) |
| Config | `modules/gaming/steam.nix` |
| Data | `/games/steam-library` (`steamapps` there); `~/.local/share/Steam` (Steam's own files) |
| Secrets | none (your Steam login lives inside Steam) |

## How it's set up

Sources: `modules/gaming/steam.nix`, `modules/hardware/disks.nix`, README "Steam".

- `programs.steam.enable = true`.
- At boot, tmpfiles rules make:
  - `/games` (root-owned)
  - `/games/steam-library` and `/games/steam-library/steamapps` (owned by `rileyt`, group `users`)
  - `~/.local/share/Steam`
  - the link `~/.local/share/Steam/steamapps` -> `/games/steam-library/steamapps` (`L+`, so it is put back if something replaces it).
- Why: a library under the Nix store disappeared on rebuild. `steamapps` is Steam's default library, so pointing it at `/games` keeps everything outside the store.
- `/games` is on the root disk. The NTFS USB drive at `/mnt/game-drive` (`modules/hardware/disks.nix`) is not for the Steam library (README).
- The module sets no firewall options, so Steam Remote Play and similar ports are not opened.

## Hook it up

1. Start Steam from the app menu and sign in.
2. Install Wallpaper Engine from inside Steam after signing in (README).
3. Proton (for Windows games) is chosen per game in Steam: right-click the game, Properties, Compatibility.

## Use it

1. Confirm the library link is in place.
   Why: if the link is wrong, Steam installs into a fresh folder and "loses" your games.
   ```sh
   readlink ~/.local/share/Steam/steamapps
   ```
   Check: prints `/games/steam-library/steamapps`.

2. See how much room is left for games.
   ```sh
   df -h /games
   ```
   Check: the Avail column.

3. See what is installed.
   ```sh
   ls /games/steam-library/steamapps/common
   ```
   Check: one folder per installed game (Steam's standard layout; the folder appears after the first install).

## Start, stop, restart

Steam is a normal app: start it from the menu or with:
```sh
steam
```
Quit it from Steam's menu (Steam, Exit). If it hangs:
```sh
pkill -f steam
```

## Health and logs

```sh
command -v steam
```
```sh
readlink ~/.local/share/Steam/steamapps
```
```sh
ls -ld /games /games/steam-library /games/steam-library/steamapps
```
```sh
df -h /games
```
```sh
pgrep -af steam
```
The tmpfiles rules run at boot; their log:
```sh
journalctl -u systemd-tmpfiles-setup -b --no-pager -n 30
```

## Turn it on or off for good

The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md); the `nixctl` commands are in [nixctl](nixctl.md).

The line is `my.gaming.steam.enable = true;` in `hosts/nixos/default.nix`.

1. Go to the repo on `staging`.
   ```sh
   cd /etc/nixos
   git switch staging
   git pull
   ```
2. Flip the line.
   ```sh
   nixctl disable gaming/steam
   ```
   (Back on: `nixctl enable gaming/steam`.)
3. Check the config.
   ```sh
   nixctl check
   ```
   Check: `RESULT: OK`.
4. Commit and push.
   ```sh
   git commit -am "steam: turn off"
   git push
   ```
   Why: `check.yml` builds on runner `nixos`, `promote` moves `main`, Comin switches within about 60 seconds.
   Check: `command -v steam` prints nothing after the switch (or a path when turning on).

## Change its settings

- Library location: change `library = "/games/steam-library";` in `modules/gaming/steam.nix`. Move the existing files there first, or Steam will see an empty library. Do not use `/mnt/game-drive` (NTFS).
- Steam's own settings (downloads, Proton version, controller) are inside Steam and are not in the repo.

## Troubleshooting

**Steam shows no installed games after an update or reboot**
- Cause: `~/.local/share/Steam/steamapps` is not the link to `/games/steam-library/steamapps`.
- Check:
  ```sh
  readlink ~/.local/share/Steam/steamapps
  ```
  ```sh
  ls /games/steam-library/steamapps
  ```
- Fix: the games are still in `/games/steam-library/steamapps`. Quit Steam and reboot (tmpfiles' `L+` rule puts the link back at boot).

**"Not enough disk space"**
- Check: `df -h /games`.
- Fix: uninstall games in Steam. `/games` shares the root disk with the system, so `nixctl clean` (deletes old system versions, keeps 5) also frees space.

## Remove it

Turn it off as above. Steam leaves the system, but `/games/steam-library` and `~/.local/share/Steam` stay on disk with every game and Wallpaper Engine. Turning it back on (`nixctl enable gaming/steam`, deploy) gives Steam back with the same library. To really free the space, delete `/games/steam-library` by hand (this cannot be undone).

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
