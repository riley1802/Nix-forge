# Timeshift

**Device:** Minty · **Installed by apt** · **Last checked:** 2026-12-06

Timeshift takes system snapshots so you can roll Minty back after a bad update.

## At a glance
| | |
|---|---|
| Version | 25.12.4 |
| Config | `/etc/timeshift/timeshift.json` |
| Schedule | daily, keep 5, rsync mode, **home folder not included** |
| Runs from | `/etc/cron.d/timeshift-hourly` (`timeshift --check --scripted`) |
| Snapshots | `/timeshift/snapshots` on the main disk |

Snapshots live on the same disk, so a dead disk loses them too. Your files in `/home/riley` aren't in them.

## Use it
GUI: open **Timeshift** from the menu. Terminal:
```sh
sudo timeshift --list
```
```sh
sudo timeshift --create --comments "before update"
```
Roll back: `sudo timeshift --restore` and pick a snapshot (reboots). If Minty won't boot, use a Mint live USB and run Timeshift from there.

## Health
```sh
ls /timeshift/snapshots
```
Check: the newest folder is from the last day or two.

## Change its settings
In the GUI, **Settings → Schedule / Users**. Changing it rewrites `timeshift.json`.

## Remove it
`sudo apt remove timeshift`, then `sudo rm -r /timeshift` to free the space.

## Tested
Ran read-only on Minty on Dec 6, 2026: `timeshift --version`, `ls /timeshift/snapshots` (newest Nov 30 to Dec 5). Not run: anything with sudo.
