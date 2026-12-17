# Overnight agent

**Devices:** NixOS desktop (does the work), Minty (wakes, runs the model) · **Module:** `modules/services/openhands/` and `minty/overnight-agent/` · **Last checked:** 2026-12-13

The overnight agent builds and fixes things while you sleep. At 2 AM a timer wakes Minty. Once Minty has been idle for 30 minutes, it tells the desktop to start. The desktop's night copy of [OpenHands](openhands.md) works through the task list with **Qwen4 256K** on [PolyStrata](polystrata.md). Each task ends in a pull request. **Qwen3.6** posts a short report on it. You merge it, or reply with what to change, and it works on your reply the next night. It never merges and stops starting work at 8 AM.

Problems it notices, and failures it finds in a hunt with spare time, become issues labeled `overnight-found`. They wait for you: add the `overnight` label to one and a later night works on it.

## At a glance
| | |
|---|---|
| Task list | open issues labeled `overnight` in [Nix-forge](https://github.com/riley1802/Nix-forge/issues?q=is%3Aopen+label%3Aovernight) and [Cassini](https://github.com/riley1802/cassini/issues?q=is%3Aopen+label%3Aovernight), oldest first |
| Its own finds | issues labeled `overnight-found`; they run only after you add `overnight`. At most 10 per task |
| Order each night | 1. your feedback on its open PRs, 2. issues, 3. Cassini's build plan, 4. a hunt (checks and tests, file what fails), in parts (see [The hunt, in parts](#the-hunt-in-parts)) |
| When | timer at 2:00 on Minty; starts after 30 idle minutes; stops at 8:00; 2 h per task |
| Where it works | desktop, night copy of OpenHands: https://nixos.taile9f484.ts.net:8101 (the night's chats show up there) |
| Who can write to GitHub | the night script on the desktop, never the agent. It pushes only `overnight/` branches, never forces, never merges, and refuses `.github`, `.githooks`, `secrets`, `tools`, `flake.nix`, `flake.lock` and keys. A refused change to those paths is posted as an issue "Needs your ok: ..." with the change in it; nothing is applied |
| Checks | it waits up to 60 minutes for GitHub's checks and gives the agent the failed logs, at most twice |
| Reports | a comment on the task's PR, or on its issue; Cassini work with no PR goes to the issue "Overnight agent: Cassini plan" |
| Alerts | ntfy topic `overnight`, only when something fails |
| Units, desktop | `openhands-overnight.path`, `openhands-overnight.service`, `openhands-overnight-check.service`, `podman-openhands-night.service` |
| Units, Minty | `overnight-agent-wake.timer` and `.service` (system), `overnight-agent.service` (user) |
| Logs, desktop | `/var/lib/openhands/overnight/logs/<date>/` |
| Logs, Minty | `journalctl --user -u overnight-agent.service` |
| Screen tests | for Cassini work: the desktop's emulator, and the Fold only while it is plugged in. See [Screen tests](#screen-tests) |
| If the model goes away | it waits 10 minutes. Back in time: the night carries on. Unfinished commits are kept, not pushed |

## Hook it up (once, after the merge)
Do [the OpenHands guide](openhands.md#hook-it-up) first: its steps 3 and 4 make the two GitHub tokens and save them.

1. **Get Minty's start key.**
   Why: Minty needs a key that can do two things on the desktop, say "start" and ask "are you done", and nothing else. On Minty:
   ```sh
   git -C ~/Nix-forge pull && bash ~/Nix-forge/minty/overnight-agent/install.sh
   ```
   Check: the first time it ends with `RESULT: nothing else changed` and prints one line starting `ssh-ed25519`. That is the public half, safe to share.
2. **Give the desktop that key.**
   Why: the desktop only accepts keys written in Nix-forge. Add the line to `hosts/nixos/default.nix` as `my.services.openhands.overnight.triggerKeys = [ "ssh-ed25519 ... overnight-start" ];` in a PR (or ask an agent to), and merge it.
   Check: after the deploy, run step 1's command again. It ends with `RESULT: installed. The night now runs on the desktop.`
3. **Check the desktop is ready.**
   Why: proves the model and the night copy answer and the night token has the permissions it needs (nothing is changed on GitHub), and lists tonight's work without doing any. The day token is tested by `pkexec openhands-keys`. On the desktop, with Minty awake:
   ```sh
   pkexec systemctl start openhands-overnight-check.service
   ```
   ```sh
   journalctl -u openhands-overnight-check.service -n 20 --no-pager
   ```
   Check: `preflight ok` and the open `overnight` issues.

The ntfy topic `overnight`, the token on Minty (`~/.config/overnight-agent/ntfy-token`) and `xprintidle` are already set up from the earlier version. `install.sh` says `MISS` for either of the last two if not.

## Use it
- **Give it a task:** tell me in the chat; I write the issue with the `overnight` label. You can also make one on GitHub. Write what to do and what "done" means. For another repo, put `Repo: riley1802/cassini` on its own line.
- **Approve one of its finds:** open the `overnight-found` issue, tap **Labels** and tick `overnight`.
- **Turn one down:** close the issue. A find with the same title is never filed again.
- **Answer its question:** reply on the issue (or on "Overnight agent: Cassini plan").
- **Ask for changes:** comment on its PR, or on lines of it. Only your own comments count.
- **Done with a task:** merge the PR, or close the PR and the issue.

## Watch it
Open https://nixos.taile9f484.ts.net:8101 on any tailnet device. Each task is its own chat, so you can read what it is doing. The sign-in key: `pkexec sed -n 's/^LOCAL_BACKEND_API_KEY=//p' /var/lib/openhands/night/env` on the desktop. To follow the script instead:
```sh
journalctl -u openhands-overnight.service -f
```

## Start, stop
- **Run now, from the desktop** (real work; stops at the next 8:00; Minty must be awake):
  ```sh
  pkexec systemctl start --no-block openhands-overnight.service
  ```
  Check: `systemctl is-active openhands-overnight.service` says `activating`.
- **Run now, from Minty** (the way 2 AM does it, without the idle wait): `OVERNIGHT_SKIP_IDLE=1 ~/.local/lib/overnight-agent/overnight-trigger.sh`
- **Stop tonight's run:** on the desktop, `pkexec systemctl stop openhands-overnight.service`, then `pkexec systemctl restart podman-openhands-night.service` to stop the agent that is mid-task.
- **Turn the timer off:** on Minty, `pkexec systemctl disable --now overnight-agent-wake.timer`
- **Turn it back on:** on Minty, `pkexec systemctl enable --now overnight-agent-wake.timer`
- **Next run:** on Minty, `systemctl list-timers overnight-agent-wake.timer --no-pager`

A deploy during a night does not restart the run or the night copy.

## Health and logs
On the desktop:
```sh
ls /var/lib/openhands/overnight/logs/
```
```sh
less /var/lib/openhands/overnight/logs/$(date +%F)/run.log
```
Each task also has `*.prompt.md`, `*.result.md`, `*.report.md`, and `*.checks.log` when checks failed.

On Minty:
```sh
journalctl --user -u overnight-agent.service -n 30 --no-pager
```
```sh
journalctl -u overnight-agent-wake.service -b --no-pager
```

## Change its settings
| What | Where | Default |
|---|---|---|
| Stop time and idle wait on Minty | `~/.config/overnight-agent/agent.env`: `STOP_AT`, `IDLE_MINUTES` | `08:00`, `30` |
| Stop time and task length on the desktop | the defaults at the top of `modules/services/openhands/overnight/overnight.sh`: `STOP_AT`, `TASK_MAX_SECONDS` | `08:00`, `7200` |
| Wake time | `minty/overnight-agent/systemd/overnight-agent-wake.timer`, then run `install.sh` | `02:00` |
| Model, port | `modules/services/openhands/openhands.nix` | Qwen4 256K, `8101` |
| What the agent is told | `modules/services/openhands/overnight/prompts/` and `agent-skills/skills/overnight-agent/SKILL.md` | |

## The hunt, in parts
The hunt runs as several small tasks, not one per repo, so none of them runs into OpenHands' limit of 500 steps (the Cassini hunt hit it on Dec 14). Your picks, Dec 15 2026:
- **The parts** are a list in `modules/services/openhands/overnight/hunt-parts.txt`, one line each: `repo | part | what to check`, for example `cassini | hub | the hub's tests in backend/hub`. `repo` is `nix-forge` or `cassini`; the part's name is letters, digits and `-`. Edit the list in a PR; a line that doesn't fit is skipped and named in the night's log.
- **Time:** each part gets an equal share of the time still left when it starts. A part that ends early leaves its time to the next one.
- **What you see:** each part's log and report is named `hunt-<repo>-<part>` (for example `hunt-cassini-hub`), and what it finds is filed as `overnight-found` issues, as before.

## Screen tests
The night copy (and the day copy, with the same key) signs in to this desktop with a key and can only run the phone tools: the emulator, mobile-mcp, copying in an APK and reading logs. No shell, and no Maestro (below). Nothing to set up: the desktop makes the key (`openhands-phone-key.service`).

- **While the Fold is plugged in, the night copy has the use of your phone:** it can install any APK on it, open any app, see the screen, read the clipboard, and tap and type anywhere. Unplug it at night unless you want that.
- On the desktop, only a fixed list of mobile-mcp tools gets through. Uninstalling an app, wiping app data, running several tools in one call and the cloud devices are not on it.
- Maestro is left out: a Maestro test flow can read any file of your desktop user. (The laptop agent's phone key still allows it.)
- The key works only from the two OpenHands networks (`10.90.1.0/24` for the day copy, `10.90.2.0/24` for the night copy), and the day copy now uses the same key (read-only, same limits). No other container is let in to the SSH port by this module.
- Both copies run their own build of the image, with `ssh` and the tools in `image/tools.list` added (`openhands-image-night.service`, `openhands-image-day.service`). The first build after an OpenHands change needs internet.
- If the desktop's tools cannot be reached, the task carries on and says nothing was tested on screen.

## Unfinished work
Work cut off because the model went away stays on the desktop. To list it (Cassini's is `riley1802__cassini.git`):
```sh
pkexec git --git-dir=/var/lib/openhands/overnight/clones/riley1802__nix-forge.git for-each-ref refs/unfinished
```

## Troubleshooting
| Symptom | Likely cause | Check | Fix |
|---|---|---|---|
| Nothing happened overnight | timer off, Minty shut down, or never idle | the two Minty logs above | enable the timer; leave Minty asleep, not off; close games |
| Alert "not started" | the desktop is off, or does not accept the key | `bash ~/Nix-forge/minty/overnight-agent/install.sh` on Minty | turn the desktop on, or redo Hook it up steps 1 and 2 |
| Alert "PolyStrata does not answer" | Minty asleep or PolyStrata stopped | on Minty, `systemctl --user status polystrata` | `systemctl --user restart polystrata` |
| Alert "night copy does not answer" | its container is down | `systemctl is-active podman-openhands-night.service` | `pkexec systemctl restart podman-openhands-night.service` |
| Alert "GitHub refused the token" | the night token expired or misses a repo | github.com, Fine-grained tokens | make it again, then `pkexec openhands-keys` |
| Alert "the night token is not enough" | a permission is missing; the alert names it | github.com, the token, **Add permissions** | then `pkexec openhands-keys`, pressing Enter at both questions |
| Report says "Not published (blocked)" | the change touches a protected path or holds a key | the report names it | for a protected path, read the "Needs your ok" issue and have a daytime agent apply it |
| Alert "night copy does not answer" after an update | its image did not build (no internet) | `journalctl -u openhands-image-night.service -n 30 --no-pager` | `pkexec systemctl restart podman-openhands-night.service` once online |
| Cassini reports always say nothing was tested on screen | the key or the desktop's SSH | `journalctl -u openhands-phone-key.service -n 10 --no-pager` | `pkexec systemctl restart openhands-phone-key.service` |
| Its finds never run | they lack the `overnight` label | the issue's labels | add `overnight` |
| Alert "lost the desktop" | the desktop restarted or slept mid-run | desktop's `run.log` | keep the desktop awake at night |

## Remove it
1. On Minty: `pkexec systemctl disable --now overnight-agent-wake.timer`
2. On Minty: `pkexec rm /etc/systemd/system/overnight-agent-wake.timer /etc/systemd/system/overnight-agent-wake.service /usr/local/lib/overnight-agent/overnight-agent-wake.sh && pkexec systemctl daemon-reload`
3. On Minty: `rm -r ~/.config/systemd/user/overnight-agent.service ~/.local/lib/overnight-agent && systemctl --user daemon-reload`
4. Desktop: remove the `triggerKeys` line in `hosts/nixos/default.nix` in a PR. Logs stay in `/var/lib/openhands/overnight`.

## Go back to the old night (Qwen Code on Minty)
The old script is still in the repo until you say to remove it. On Minty, check out the commit from before this change and run its installer:
```sh
git -C ~/Nix-forge checkout 75eef9f && bash ~/Nix-forge/minty/overnight-agent/install.sh; git -C ~/Nix-forge checkout -
```
Check: it ends with `RESULT: installed`.

## Tested
In the cloud only, Dec 13, 2026, **not yet on your machines**: the night script against stand-ins for GitHub and OpenHands (feedback, issues, Cassini, hunt, fix rounds, refusals), and the start signal, the gate and the key command against stand-ins. Screen tests: the night image and key worked against a real SSH server, and the real agent server listed and called tools over it, with stand-ins for the phone servers. The filter was checked against mobile-mcp 1.0.21's real tool list. Not tried at all: a real night with Qwen4, ssh from Minty to the desktop, the real GitHub tokens, the emulator from the night copy.

Since then, on your machines (Dec 13): Minty's start key, the night image with the Fold listed by the night copy, and the check in step 3 reading both repos. A real night has still not run.
