# n8n workflow export

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/n8n-export.nix` · **Last checked:** 2026-12-08

Every night at 4 AM this saves a JSON copy of every n8n workflow, one file per workflow, and keeps 30 nights. It is the safety net for letting Nod edit workflows: if Nod (or you) breaks a workflow and nobody notices for a few days, the version from before is still here.

Why it is needed: n8n keeps old versions of each workflow, but without a paid licence it throws them away after 24 hours. After that, n8n alone cannot roll back.

## At a glance
| | |
|---|---|
| What runs | `n8n export:workflow --backup` (n8n's own command), as n8n's user |
| When | daily at 04:00, at every boot, and once at the deploy that adds it. A night the desktop was off runs at the next boot |
| Unit | `n8n-export.service` (one run), `n8n-export.timer` (the schedule), `n8n-export-alert.service` (failure message) |
| Saved to | `/var/lib/private/n8n-export/` (root only), one folder per run named like `2026-12-09_0400`, one `<workflow id>.json` per workflow |
| Kept | 30 nights. Older folders are deleted; the newest folder is never deleted |
| Alert | a failed run posts to the ntfy topic `backup`. A good night sends nothing |
| Read it | `n8n-export-copy` (lists nights), `n8n-export-copy NIGHT` (copies one night to `~/n8n-restore/NIGHT`) |
| Not in it | saved credentials (passwords, API keys, sign-ins). Workflows only point to them; they stay in n8n's own database |

## How it's set up
Sources: `modules/services/n8n-export.nix`, `modules/services/n8n.nix`, `modules/infra/backup.nix` (alert pattern), n8n's CLI docs (https://docs.n8n.io/hosting/cli-commands/#export-workflows-and-credentials).

- Riley's picks (Dec 8, 2026): Nod connects to n8n with an access token and every workflow is switched on for it; Nod asks before it publishes, unpublishes, archives or runs a workflow; the safety net is this nightly export; keep 30 nights. The 4 AM time was my choice, an hour before the restic backup's 5 AM; change it any time (see Change its settings).
- n8n runs as a systemd "dynamic user" called `n8n`, with its data in `/var/lib/private/n8n`. The export unit uses the same user name, the same data folder and n8n's own settings, so the export command opens n8n's own database. n8n keeps running while the export runs.
- `--backup` means: every workflow, pretty-printed, one file each. Archived workflows are included.
- Each run writes into a hidden `.partial-…` folder first and renames it to the run's time only if the export worked. A folder with a time name is a complete night.
- If n8n has no workflows yet, the run saves nothing and still counts as fine.
- The export folder is root only (that is how systemd dynamic users work). `n8n-export-copy` asks for your password through pkexec, copies one night into your home and makes you the owner.
- When the restic backup is on, it copies `/var/lib/private`, which includes these exports. The backup is off today.
- Needs `services/n8n` on. Turning this on adds the line to `hosts/nixos/default.nix` below.

## Hook it up
Nothing to do. It starts on its own at the deploy that adds it, and that first run makes a copy before Nod is connected.

Check after the deploy:
```sh
systemctl status n8n-export.service --no-pager
```
The last run shows `status=0/SUCCESS` and a line like `n8n-export: saved 7 workflows in /var/lib/n8n-export/2026-12-08_2215`. (Inside the unit the folder is called `/var/lib/n8n-export`; from outside it is `/var/lib/private/n8n-export`.)

## Use it
**See which nights exist.**
```sh
n8n-export-copy
```
It asks for your password and lists the folders, oldest first.

**Get one night's files.**
```sh
n8n-export-copy 2026-12-09_0400
```
Put the night you want in place of the example. Check: it prints `Copied to /home/rileyt/n8n-restore/2026-12-09_0400`, and that folder holds one `.json` per workflow. Each file's `"name"` field is the workflow's name.

**Find a workflow's file by name.**
```sh
grep -l '"name": "Ask My Homelab"' ~/n8n-restore/2026-12-09_0400/*.json
```
Put the workflow's name in the quotes.

**Roll a workflow back.**
1. First try n8n's own version history (the clock icon in the workflow's editor). If the bad edit is less than 24 hours old, restore it there; that also keeps settings.
2. Older than that: open the file from step "Find a workflow's file" in a text editor and copy all of it.
3. Open the broken workflow in n8n, select every node (Ctrl+A), delete them, and paste (Ctrl+V). n8n turns the pasted JSON back into nodes and connections. Save.
   Why this way: the workflow keeps its id, so its webhook addresses and anything pointing at it still work.
4. If it was published, publish it again so the restored version is the one that runs.
5. Check: open the workflow and run it once by hand, or wait for its trigger.

Pasting restores nodes and connections, not the workflow's own settings (timezone, error workflow). Set those again by hand if they changed. Menu and icon names are n8n's own and were read from n8n's docs, not tried here.

**Get an archived workflow back.** Archiving is undoable inside n8n (its archived filter, then unarchive), so the export is only needed if it was deleted after that.

**Clean up.** `~/n8n-restore` is yours; delete it when done.

## Start, stop, restart
It is a one-shot job, so there is nothing to stop. Run it now (asks for your password):
```sh
pkexec systemctl start n8n-export.service
```
Check: `systemctl status n8n-export.service --no-pager` shows the new line, and `n8n-export-copy` lists a new night.

See the schedule:
```sh
systemctl list-timers n8n-export.timer --no-pager
```

## Health and logs
```sh
systemctl status n8n-export.service --no-pager
```
```sh
journalctl -u n8n-export.service -n 40 --no-pager
```
```sh
systemctl list-timers n8n-export.timer --no-pager
```
- A good run ends with `n8n-export: saved N workflows in …`. Deleted old nights are listed by path in the same log.
- A failed run posts to ntfy topic `backup` with its last log lines (title "n8n workflow export failed"). Check that the alert itself ran: `journalctl -u n8n-export-alert.service -n 20 --no-pager`.

## Turn it on or off for good
The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md); `nixctl` is in [nixctl](nixctl.md).

Line in `hosts/nixos/default.nix`:
```
my.services.n8n.export.enable = true; # n8n export: nightly 4 AM JSON copy of every workflow, 30 nights kept; a failed run posts to ntfy "backup"
```
Set it to `false` to stop the nightly runs. Turning it off doesn't delete the saved nights.

## Change its settings
Options, set under the line above in `hosts/nixos/default.nix`:
```
my.services.n8n.export.time = "04:00";        # daily run time, 24-hour, local time
my.services.n8n.export.keepDays = 30;         # nights kept
my.services.n8n.export.alertTopic = "backup"; # ntfy topic for a failed run
```
Each night is small (plain text, a few KB to a few hundred KB per workflow), so keeping more nights costs little disk.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| ntfy "n8n workflow export failed" | n8n's command failed (database locked, n8n mid-update) | `journalctl -u n8n-export.service -n 40 --no-pager` | Read the first error, then run it again with `pkexec systemctl start n8n-export.service` |
| No new night after 4 AM | The desktop was off or asleep | `systemctl list-timers n8n-export.timer --no-pager` | It runs at the next boot by itself |
| Log says "n8n has no workflows yet" | n8n is empty | n8n's page | Nothing to fix; the next run with workflows saves them |
| `n8n-export-copy` says "No night called" | Typo in the name | `n8n-export-copy` | Copy a name from the list exactly |
| Restored workflow fails on a credential | Credentials aren't in the export | The node's credential field | Pick the credential again in the node |
| No ntfy alert on a failure | The `apps_token` line is missing or ntfy is down | `journalctl -u n8n-export-alert.service -n 20 --no-pager` | See [ntfy](ntfy.md) |

## Remove it
1. Set `my.services.n8n.export.enable = false` (or delete the line) and deploy. The timer and both units go; `n8n-export-copy` goes.
2. What stays: `/var/lib/private/n8n-export` with every saved night. Nothing deletes it.
3. To wipe it (root, cannot be undone):
   ```sh
   pkexec rm -rf /var/lib/private/n8n-export
   ```

## Tested
Checked before the pull request: the module evaluated against the pinned nixpkgs (nixos-26.05), and all three scripts passed shellcheck. Not run on the desktop yet; the first real run happens at the deploy that adds it.
