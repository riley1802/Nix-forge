# nixctl

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/system/nixctl.nix` (script `tools/nixctl.sh`) · **Last checked:** 2026-12-22

`nixctl` is the one command for looking at and changing this computer's NixOS config safely. Every run ends with a `RESULT:` line (OK or FAIL) and usually a `NEXT:` line telling you what to do next.

## At a glance
| | |
|---|---|
| Address | none (a terminal command) |
| Local port | none |
| Unit | `nixctl-sync.timer` and `nixctl-sync.service` (every 5 minutes); `apply` also runs `nixctl-switch-to-configuration` and a `nixctl-revert` watcher as short-lived units |
| Config | `tools/nixctl.sh`, `modules/system/nixctl.nix` |
| Data | `~/.local/state/nixctl/` (`last.log`, `sync.log`, lock file), works on the repo at `/etc/nixos` |
| Secrets | none (it refuses edits under `secrets/`) |

## How it's set up
Source files: `tools/nixctl.sh`, `modules/system/nixctl.nix`, `README.md`, `docs/agents/nix-agent.md`.

- Installed for everyone as `/run/current-system/sw/bin/nixctl`. Always on (no on/off switch).
- Works on the repo at `/etc/nixos` (override with `NIXCTL_REPO`) and the host file `hosts/<hostname>/default.nix`.
- A sudo rule lets `rileyt` run `nixctl` as root **without a password**. So `apply`, `rollback` and `clean` never ask for one. Anything that can run commands as you can change the whole system through it.
- Safety guards before `check`/`apply`: refuses edits to `hardware-configuration.nix`, anything in `secrets/`, a hand-edited `flake.lock`, any change to `system.stateVersion`, and anything that looks like a password or token written into a `.nix` file.
- `/etc/nixos` keeps itself up to date with `origin/main`, the branch the desktop deploys from (deploys use Comin's own clone). `nixctl-sync.timer` runs `nixctl sync` every 5 minutes, and `apply` and `update` do the same just before they run. Local commits and unsaved edits are kept (unsaved edits end up staged). If GitHub can't be reached, it prints a `WARNING:` and uses the last copy of `origin/main` it saw.
- It only updates the `staging` or `main` branch, and leaves a merge or rebase you are in the middle of alone. If your own change clashes with a deployed one, everything is put back as it was and the desktop shows a notification, once. While the checkout can't be updated, `apply` and `update` refuse, so they can't undo a deploy.
- `apply` uses a dead-man switch: it activates the new system as a test, waits for services to settle, and if any service newly broke (or the process dies) it switches back to the old system.
- With GitOps (see [GitOps and deploys](gitops-and-deploys.md)), `apply` is for quick local tries. It commits locally and does not push; the next `main` commit Comin deploys replaces whatever `apply` did.

## Hook it up
Nothing to connect. Run it from any folder in a terminal (Konsole). If it says `config repo /etc/nixos not found`, set `NIXCTL_REPO` to the repo folder.

## Use it
Every subcommand, from `nixctl help`:

### Look (change nothing)
| Command | What it does | When to use it |
|---|---|---|
| `nixctl help` | Lists every command | You forgot one |
| `nixctl map` | Every module, `on`/`off`/`always`, and its one-line description | Find a module's name before enable/disable |
| `nixctl status` | Running system version, unsaved edits in `/etc/nixos`, broken services, free disk on `/nix/store` and `/boot`, last 5 commits | First thing when something seems wrong |
| `nixctl search WORD` | Finds a package name (exact name is instant; otherwise searches all of nixpkgs, first time can take minutes) | Before `pkg add` |
| `nixctl option NAME` | Checks an option exists and shows its type, default, current value and description | Before writing a setting into a module |
| `nixctl logs UNIT` | Last 60 log lines of a service this boot (`.service` is added if you leave it off) | A service is broken |
| `nixctl version` | Prints the nixctl version | Rarely |

### Change files (nothing happens until apply or a push)
| Command | What it does | When to use it |
|---|---|---|
| `nixctl pkg add NAME...` | Adds programs to `hosts/nixos/packages.nix` (checks the name exists first) | Install a program |
| `nixctl pkg remove NAME...` | Removes programs from that list | Uninstall a program |
| `nixctl new GROUP/NAME "what"` | Makes a new, off module file `modules/GROUP/NAME.nix` | Start a new service module |
| `nixctl enable GROUP/NAME` | Sets `my.GROUP.NAME.enable = true;` in `hosts/nixos/default.nix` | Turn a module on |
| `nixctl disable GROUP/NAME` | Removes that module's enable line (modules with no on/off switch refuse) | Turn a module off |

### Apply
| Command | What it does | When to use it |
|---|---|---|
| `nixctl check` | Formats changed files, stages everything in git, evaluates the config. Builds and changes nothing | After an edit, to catch mistakes in seconds |
| `nixctl apply "message"` | Evaluate, build, activate as a test, health check, then make it permanent and commit locally. Rolls back by itself if a service breaks | A local try without waiting for CI |
| `nixctl undo` | Throws away unsaved edits in `/etc/nixos` (kept in `git stash`, get them back with `git stash pop`) | An edit went wrong before applying |
| `nixctl rollback` | Switches to the previous system version, and git-reverts the last commit if it was a `nixctl:` commit. Needs no unsaved edits | The system just changed and something broke |

### Upkeep
| Command | What it does | When to use it |
|---|---|---|
| `nixctl update [INPUT]` | `nix flake update` (all inputs, or just one such as `nixpkgs`), then `apply` | Update software |
| `nixctl sync` | Gets what is deployed into `/etc/nixos`, keeping your changes | Runs by itself; by hand if you can't wait 5 minutes |
| `nixctl clean [KEEP]` | Deletes old system versions (keeps the newest 5 by default, minimum 2), garbage-collects the store, rewrites the boot menu | Disk getting full |
| `nixctl audit` | Lists ways to save disk, speed up, and tidy the config, each with a FIX line | Now and then |

### Walkthrough: turn a module on, the GitOps way
1. **Find the name.** Why: enable needs `GROUP/NAME`.
```sh
nixctl map
```
Check: the module is listed, state `off`.
2. **Switch to staging.** Why: only staging deploys. `nixctl sync` brings it up to date.
```sh
git -C /etc/nixos switch staging
nixctl sync
```
3. **Turn it on.** Put the module's name from the map in place of `GROUP/NAME` (for example `agents/searxng`).
```sh
nixctl enable GROUP/NAME
```
Check: `RESULT: OK GROUP/NAME is set to on (not applied yet)`.
4. **Test it evaluates.**
```sh
nixctl check
```
Check: `RESULT: OK`. On FAIL, read `ERROR:`, `WHERE:` and `NEXT:`.
5. **Commit and push** as in [GitOps and deploys](gitops-and-deploys.md).

## Start, stop, restart
`nixctl` itself is a command. If a run says `another nixctl is running`, wait a minute. An interrupted `apply` is brought back to the old system by the `nixctl-revert` watcher. The sync timer:
```sh
systemctl status nixctl-sync.timer
journalctl -u nixctl-sync.service -n 20
```

## Health and logs
```sh
nixctl status
```
```sh
nixctl version
```
```sh
cat ~/.local/state/nixctl/last.log
```
`last.log` is the full output of the last evaluate/build.

## Turn it on or off for good
Always on (no on/off switch). Not something to turn off.

## Change its settings
Edit `tools/nixctl.sh` (the script) or `modules/system/nixctl.nix` (install, sudo rule and sync timer), commit, push `staging`. The new version is on the system after the deploy. Environment variables it reads: `NIXCTL_REPO`, `NIXCTL_HOST`, `NIXCTL_SIMULATE=1` (dry run of apply/rollback, prints what it would do).

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| `RESULT: FAIL the config has an error` | Typo or wrong option | read `ERROR:` and `WHERE:` | Fix that file and line; `nixctl option NAME` for real option names |
| `RESULT: FAIL ... rolled back` | A service broke on the new system | read the `BROKEN UNITS:` line | `nixctl logs UNIT`, fix, apply again |
| `... commit(s) behind what is deployed`, or the "NixOS config needs you" notification | `/etc/nixos` couldn't update itself: your change clashes with a deployed one, it is on another branch, or a merge is unfinished | read the reason after the colon; `git -C /etc/nixos status` | Do what the `NEXT:` line says. For a clash, ask Claude to settle it, or `nixctl undo` to drop unsaved edits (a clashing local commit needs Claude) |
| `files in secrets/ were changed` | Guard | `git -C /etc/nixos status` | Secrets change only by hand with agenix; `nixctl undo` if accidental |
| `rollback needs a clean tree` | Unsaved edits | `nixctl status` | `nixctl undo` first |
| `sudo: a password is required` | Old system without the sudo rule | `sudo -l` | Run the bootstrap once: `pkexec nixos-rebuild switch --flake /etc/nixos` |
| `map` shows a module `off` that is running; `disable` says OK but nothing changes; `enable` adds a line that then fails `nixctl check` | The module file sits in a subfolder (e.g. `modules/dev/ledger-rush-release/ledger-rush-release.nix`). nixctl builds the option name from the path (`my.dev.ledger-rush-release.ledger-rush-release`), which doesn't match the real line (`my.dev.ledger-rush-release.enable`) | `grep -n 'ledger-rush-release' /etc/nixos/hosts/nixos/default.nix` | Edit the `enable` line in `hosts/nixos/default.nix` by hand |
| After `apply`, Comin later undoes it | `main` doesn't have the change | `git -C /etc/nixos status` | Push the change to `staging` |

## Remove it
It has no on/off switch; it stays. The state folder `~/.local/state/nixctl/` can be deleted any time; it is recreated.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
