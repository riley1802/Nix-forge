# What's running

**Device:** NixOS desktop (`nixos`) and Minty · **Module:** `modules/services/whats-running/` · **Last checked:** Dec 13 2026, in a throwaway NixOS test machine only, not yet on your computers

A read-only page listing what is running on a computer: services, containers and
programs listening on the network, who started each one, and which file it came
from.

## At a glance

| | Desktop | Minty |
|---|---|---|
| Open | <https://nixos.taile9f484.ts.net:8098> | <https://rileys-minty.taile9f484.ts.net:8098> |
| On this computer | <http://127.0.0.1:8098> | <http://127.0.0.1:8098> |
| Units | `whats-running-collect`, `whats-running` | the same two names |
| Marks "Not in config" | yes | no |
| Marks crashes | yes, and stopped services that should be up | crashes only |
| Sign-in | none (tailnet only) | none (tailnet only) |

## Reading the page

- **Started by you:** apps you opened and things you ran in a terminal.
- **Started by the system:** services. On the desktop, the line under each card
  is the file in this repo that sets it up. `NixOS: ...` means NixOS itself did.
- **Started by another program:** a program that a service launched.
- **Everything else:** the rest, closed until you open it.
- **Red:** crashed, or stopped when it should be running.
- **Purple "Not in config":** running, but nothing in this repo put it there.
- A popup lists the problems when you open the page, then fades after 8 seconds.
  The page refreshes itself every 10 seconds.

It never shows command lines, environment variables or file contents, and it has
no buttons that change anything. It does show program names, ports and file
paths, so anyone on your tailnet can see those.

## How it's set up

| Part | Job | Rights |
|---|---|---|
| `whats-running-collect` | reads processes, services, ports and Podman every 10 s into `/run/whats-running/state.json` | root, so it can see everything; no network |
| `whats-running` | serves the page and that file on `127.0.0.1:8098` | a throwaway user with no rights |
| Tailscale Serve | HTTPS from your tailnet to port 8098 | |

On the desktop the list of "which file sets up what" is built by Nix on every
rebuild, in `/etc/whats-running.json`.

## Hook it up

### Desktop

1. **Merge the pull request into `staging`.** That is what puts it on the
   desktop. Check: `systemctl is-active whats-running whats-running-collect`
   prints `active` twice.
2. **Open the page.** Check: <https://nixos.taile9f484.ts.net:8098> shows your
   services, and the age at the top stays under about 10 seconds.

### Minty

1. **Get the files.** In your Nix-forge clone, `git pull`. Why: the installer
   copies the program out of the clone. Check:
   `ls minty/whats-running/install.sh` prints the path.
2. **Install.** `bash minty/whats-running/install.sh` and type your password in
   the one popup. Why: it adds the two units and the Tailscale address. Check:
   the last line starts `RESULT: OK`.

## Start, stop, watch

| Task | Command |
|---|---|
| Is it up? | `systemctl status whats-running whats-running-collect` |
| Restart | `pkexec systemctl restart whats-running-collect whats-running` |
| Stop until the next boot | `pkexec systemctl stop whats-running whats-running-collect` |
| Recent errors | `journalctl -u whats-running-collect -u whats-running -n 30` |
| Raw data | `cat /run/whats-running/state.json` |

To remove it from the desktop, set `my.services.whats-running.enable = false` in
`hosts/nixos/default.nix`. On Minty:
`pkexec sh -c 'systemctl disable --now whats-running whats-running-collect; tailscale serve --https=8098 off'`.

## Tinkering

| Change | File |
|---|---|
| How things are grouped or marked | `whats_running.py`, function `build_state` |
| Look of the page | `page.html` |
| What Nix tells it about your config | `whats-running.nix` |
| Sorting tests | `python3 -B modules/services/whats-running/test_whats_running.py` |
| Whole-machine test | `nix build .#checks.x86_64-linux.whats-running` |

Minty runs a copy, so after changing the program run the installer there again.

## Limits

- It is a snapshot every 10 seconds. A program that starts and exits in between
  is never seen.
- "Which file" is the file that turns a service on or defines it. A second file
  that only adjusts it is not listed.
- Something an agent starts is marked "Not in config" only when it listens on a
  port and runs a script out of a home folder.
