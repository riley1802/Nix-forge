# What's running

**Device:** NixOS desktop (`nixos`) and Minty · **Module:** `modules/services/whats-running/` · **Last checked:** Dec 21 2026 (the phone alerts: in throwaway NixOS test machines, and the 22 addresses tried on the desktop)

A read-only page listing what is running on a computer: services, containers and
programs listening on the network, who started each one, and which file it came
from. On the desktop it also tells your phone when something is down. It takes
that job over from Uptime Kuma, which is removed in the next step of the Dec
2026 cleanup; until then both may tell the same outage.

## At a glance

| | Desktop | Minty |
|---|---|---|
| Open | <https://nixos.taile9f484.ts.net:8098> | <https://rileys-minty.taile9f484.ts.net:8098> |
| On this computer | <http://127.0.0.1:8098> | <http://127.0.0.1:8098> |
| Units | `whats-running-collect`, `whats-running`, `whats-running-alert` | `whats-running-collect`, `whats-running` |
| Phone alerts (ntfy `uptime`) | yes | no |
| Marks "Not in config" | yes | no |
| Marks crashes | yes, and stopped services that should be up | crashes only |
| Sign-in | none (tailnet only) | none (tailnet only) |

## Reading the page

- **Started by you:** apps you opened and things you ran in a terminal.
- **Started by the system:** services. On the desktop, the line under each card
  is the file in this repo that sets it up. `NixOS: ...` means NixOS itself did.
- **Started by another program:** a program that a service launched.
- **Everything else:** the rest, closed until you open it.
- **Red:** crashed, stopped when it should be running, or running but its
  address doesn't answer ("Not answering").
- **Under the title:** "Phone alerts: on. N addresses checked ... ago." If it
  says PHONE ALERTS NOT RUNNING, the alert unit has stopped.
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
| `whats-running-alert` (desktop) | once a minute, asks each watched address and reads which units crashed; tells ntfy | a throwaway user with no rights; may only reach this computer, the watched addresses and, with Podman on, Podman's network (a container's loopback port is forwarded there) |
| Tailscale Serve | HTTPS from your tailnet to port 8098 | |

On the desktop the list of "which file sets up what" is built by Nix on every
rebuild, in `/etc/whats-running.json`.

## Phone alerts (desktop)

- **What is watched:** each module adds its own address with
  `my.services.whats-running.checks.NAME = { url = "http://127.0.0.1:PORT/..."; unit = "NAME.service"; };`.
  The two Pi-hole checks (home network and over Tailscale) are in
  `hosts/nixos/default.nix`. On top of that, any service that crashes.
  The phone shows the name you give.
- **When it tells you:** something wrong three looks in a row (about 3
  minutes, so a deploy or a restart stays quiet) is told once on ntfy topic
  `uptime` at priority 4. When it's back, one quiet message (priority 2, no
  sound). A crash and a silent address of the same service count as one
  problem. Nothing counts for 5 minutes after a boot. What was told survives a
  restart, so nothing is told twice.
- **Not told:** a service stopped on purpose (red on the page, but no alert)
  unless its address stops answering; units on the ignore list
  (`my.services.whats-running.alerts.ignore`, today `n8n-export`, which tells
  the phone itself).
- **Not covered at all:** the whole desktop off, ntfy itself down, Minty, and a
  service with no web address that hangs without crashing. Unlike Uptime Kuma,
  it only checks that an address answers without an error, not what the page
  says.
- **Sign-in:** at start it asks ntfy who its token belongs to and logs
  `ntfy sign-in works, as user 'apps'`, without sending a message. It gets
  only the `apps_token` line of `/run/agenix/ntfy-passwords`, copied by root
  into `/run/whats-running-alert/ntfy-token` (mode 0400, its own user), never
  the phone's password.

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
| Is it up? | `systemctl status whats-running whats-running-collect whats-running-alert` |
| Did the alerts sign in? | `journalctl -u whats-running-alert -b \| grep 'ntfy sign-in'` |
| What the alerts see now | `cat /run/whats-running-alert/checks.json` |
| What was already told | `pkexec cat /var/lib/private/whats-running-alert/told.json` |
| Restart | `pkexec systemctl restart whats-running-collect whats-running whats-running-alert` |
| Stop until the next boot | `pkexec systemctl stop whats-running whats-running-collect` |
| Recent errors | `journalctl -u whats-running-collect -u whats-running -u whats-running-alert -n 30` |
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
| Sorting and alert rule tests, and the alert path through a real ntfy | `nix build .#checks.x86_64-linux.whats-running-unit` |
| Watch a new service | `my.services.whats-running.checks.NAME` in that service's own module |
| Turn the phone alerts off | `my.services.whats-running.alerts.enable = false` in `hosts/nixos/default.nix` |
| Whole-machine test (page and phone alerts, with a stand-in Pi and phone) | `nix build .#checks.x86_64-linux.whats-running` |

Minty runs a copy, so after changing the program run the installer there again.

## Limits

- It is a snapshot every 10 seconds. A program that starts and exits in between
  is never seen.
- "Which file" is the file that turns a service on or defines it. A second file
  that only adjusts it is not listed.
- Something an agent starts is marked "Not in config" only when it listens on a
  port and runs a script out of a home folder.
- A service turned on through a nested option (such as
  `services.prometheus.exporters.node`) is not traced to the file in this repo
  that turns it on.
