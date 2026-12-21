# Overnight agent

**Device:** Minty (what is left of it) · **Files:** `minty/overnight-agent/` · **Last checked:** 2026-12-21, from the repo only

**Status: OFF, and it can't run as it is.** The night timer on Minty was switched off on Dec 16, 2026. The half that did the work, the night copy of OpenHands on the desktop, was removed on Dec 21, 2026, together with the day copy. Your GitHub issues and pull requests from past nights are untouched.

## What's left
| | |
|---|---|
| On Minty | `overnight-agent-wake.timer` and `.service` (system, disabled), `overnight-agent.service` (user), scripts in `~/.local/lib/overnight-agent` |
| In the repo | `minty/overnight-agent/` |
| Still used | `phone-tools` (`~/.local/bin/phone-tools`) and its key `~/.ssh/overnight-phone`: daytime agents on Minty use them for the desktop's Android tools, see [Android app testing](android-testing.md#phone-tests-from-minty). Keep both |
| No longer works | the start key `~/.ssh/overnight-start`: the desktop does not accept it any more |
| On the desktop's disk | `/var/lib/openhands` (settings, keys, night logs, unfinished clones), `~/agent-projects`, `~/knowledge-base`, Podman images and volumes named `openhands-*`. Nothing deletes them |

## Check that it's off
On Minty:
```sh
systemctl is-enabled overnight-agent-wake.timer
```
`disabled` is right. If it says `enabled`, Minty would wake at 2 AM, find no desktop half, and send the ntfy alert "Overnight: not started". Turn it off:
```sh
pkexec systemctl disable --now overnight-agent-wake.timer
```

## Take Minty's half off
Leave `~/.local/bin/phone-tools` and `~/.ssh/overnight-phone` alone.

1. `pkexec systemctl disable --now overnight-agent-wake.timer`
   Why: stops the 2 AM wake. Check: `systemctl is-enabled overnight-agent-wake.timer` says `disabled`.
2. `pkexec sh -c 'rm -f /etc/systemd/system/overnight-agent-wake.timer /etc/systemd/system/overnight-agent-wake.service /usr/local/lib/overnight-agent/overnight-agent-wake.sh; systemctl daemon-reload'`
   Why: removes the system part. Check: `systemctl cat overnight-agent-wake.timer` finds nothing.
3. `rm -r ~/.config/systemd/user/overnight-agent.service ~/.local/lib/overnight-agent && systemctl --user daemon-reload`
   Why: removes your user part. Check: `systemctl --user cat overnight-agent.service` finds nothing.

## Bring it back
It needs the OpenHands module back first: `modules/services/openhands/` and its guide as they were at commit `86d829d`, plus its lines in `hosts/nixos/default.nix`, `flake.nix` and `modules/network/tailscale.nix`. That is a pull request, not a command.

## Tested
Not test-run. Written from the repo on Dec 21, 2026.
