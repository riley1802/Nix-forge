# nixctl-bridge

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/nixctl-bridge.nix` · **Last checked:** 2026-12-06

A small local command gate for the Discord operator. A caller on this computer sends it a command as a list of words; read-only commands (like `nixctl status`) run at once, commands you saved earlier run as saved, and anything else is refused until it has been approved in Discord. For nixctl itself see [nixctl](nixctl.md).

## At a glance
| | |
|---|---|
| Address | none (loopback only, not on Tailscale; do not publish it) |
| Local port | `127.0.0.1:8094`, one endpoint: `POST /run` |
| Unit | `nixctl-bridge.service` |
| Config | `modules/services/nixctl-bridge.nix` (the whole Python server is inside it) |
| Data | `/var/lib/nixctl-bridge/allowlist.json` (saved commands) |
| Secrets | `/var/lib/nixctl-bridge/token` (made on first start, mode 0600) |

## How it's set up
Sources: `modules/services/nixctl-bridge.nix`, README sections "System configuration" and "nixctl-bridge", `docs/agents/nix-agent.md`.

- `nixctl-bridge.service` runs a Python HTTP server as your user (`rileyt`, group `users`) in `/etc/nixos`, with `PATH=/run/current-system/sw/bin`. It restarts 5 s after a failure.
- State folder `/var/lib/nixctl-bridge` (mode 0700, yours). On first start the server makes a random token in `token` (0600). Every request must send the header `X-Nixctl-Token` with that value, or it gets HTTP 401.
- A request is JSON: `{"op": "...", "argv": ["command", "arg", ...]}`. `argv` is 1 to 12 strings, no pipes, no shell, no `| & ; < > $` or backticks. The command must be a program in `/run/current-system/sw/bin` that resolves into the Nix store. Shells and wrappers are blocked: `sh`, `bash`, `dash`, `zsh`, `fish`, `env`, `sudo`, `pkexec`, `busybox`, `script`, `nix-shell`, `nix`.
- Operations:
  - `guide` with `page` (`start`, `read`, `saved`, `suggest`, `nixctl`): built-in help text.
  - `classify`: says `read`, `saved`, `unknown` or rejects.
  - `read`: runs a read-only command now (allowed: `nixctl help|version|status|map|audit|search WORD|logs UNIT|option NAME`, read-only `systemctl` and `journalctl` forms, `ip`, `nvidia-smi`, read-only `git`, `ps`, `ls`, `stat`, `wc`, `du`, `head`, `tail`, `cat` on files under `/etc/nixos` but never `secrets/` or `.age` files, plus `df`, `free`, `uptime`, `date`, `uname`, `hostnamectl`, `lsblk`, `findmnt` with fixed flags).
  - `run`: runs a command only if it is in the allowlist.
  - `once`: runs any existing command once (the operator uses this after you press Approve).
  - `allow`: saves a command to the allowlist (after you agree to save).
- Timeouts: 45 s for reads, 180 s for `nixctl search`, 20 minutes for `nixctl apply`, `rollback`, `undo`, `clean`, `update`. Output is cut at 12,000 characters.
- Requests are not logged.
- The Discord operator that calls this bridge is not in this repo; how it shows Approve/Deny and where it keeps the token is not confirmed from the config.

## Hook it up
- The caller must run on this desktop and read the token from `/var/lib/nixctl-bridge/token`. Only your user (and root) can read it.
- Port 8094 must stay free for the bridge. On Dec 2 2026 the Cassini passkey file briefly used it, which put the bridge on Funnel; that is why the passkey file now has its own port 8097 (see [Cassini hub](jarvis-hub.md)).

## Use it
1. Task: check it answers. Why: no token gives 401, which proves the server is up without using the secret. Check: prints `401`.
```sh
curl -s -o /dev/null -w '%{http_code}\n' -X POST http://127.0.0.1:8094/run
```
2. Task: run a read-only command through it, the way the operator does. Why: proves the token and the command path work. The token is read from the file and not shown. Check: JSON with `"ok": true` and `nixctl status` output.
```sh
curl -s -H "X-Nixctl-Token: $(cat /var/lib/nixctl-bridge/token)" -d '{"op": "read", "argv": ["nixctl", "status"]}' http://127.0.0.1:8094/run
```
3. Task: see which commands are saved (they run with no Approve button). Check: a JSON list of command lists, or nothing if none saved.
```sh
cat /var/lib/nixctl-bridge/allowlist.json
```
4. Task: unsave a command. Why: the allowlist is state, so no rebuild is needed. Open the file, delete that entry (keep valid JSON), save. Check: `cat` it again.
```sh
nano /var/lib/nixctl-bridge/allowlist.json
```

## Start, stop, restart
These ask for your password.
```sh
sudo systemctl restart nixctl-bridge.service
```
```sh
sudo systemctl stop nixctl-bridge.service
```
```sh
sudo systemctl start nixctl-bridge.service
```
Check:
```sh
systemctl is-active nixctl-bridge.service
```

## Health and logs
```sh
systemctl status nixctl-bridge.service --no-pager
```
```sh
journalctl -u nixctl-bridge.service -n 50 --no-pager
```
(Only start-up errors show here; requests are not logged.)
```sh
ss -ltn
```
Look for `127.0.0.1:8094`. It must never appear in:
```sh
tailscale serve status
```
```sh
ls -l /var/lib/nixctl-bridge
```

## Turn it on or off for good
The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md).

The line is in `hosts/nixos/default.nix`: `my.services.nixctl-bridge.enable = true;`. This module is one file, so nixctl works.

1. Task: go to the repo clone on `staging`. Check: `git status` says "On branch staging".
```sh
cd /etc/nixos && git switch staging && git pull
```
2. Task: switch it. Check: `git diff`.
```sh
nixctl disable services/nixctl-bridge
```
(or `nixctl enable services/nixctl-bridge`)
3. Task: commit and push; `check.yml` builds, `promote` moves `main`. Check: green run in the Actions tab.
```sh
git commit -am "nixctl-bridge: off" && git push
```
4. Task: wait about a minute for Comin. Check:
```sh
systemctl is-active nixctl-bridge.service
```
With it off, the Discord operator can no longer run anything on this computer.

## Change its settings
Everything is in the Python text inside the module: `PORT = 8094`, `MAX_OUT`, `MAX_ARGS`, the timeouts, the `BLOCKED` list, the read-only rules, and the help pages (`GUIDES`). Change them through `staging` like any edit. Do not change `HOST = "127.0.0.1"`.

New token (for example if it leaked): delete the file and restart; a new one is made. The operator then needs the new value (how it gets it is not confirmed from the config).
```sh
rm /var/lib/nixctl-bridge/token && sudo systemctl restart nixctl-bridge.service
```

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Operator gets 401 | Wrong or old token | step 1 and 2 of "Use it" | Give the operator the current token |
| `{"ok": false, "error": "rejected", "kind": "rejected"}` | Bad argv: shell character, blocked command, too many words, or not read-only for `read` | `{"op": "classify", ...}` with the same argv | Use `suggest` in Discord for non-read commands |
| `"not saved; use suggest"` | `run` on a command not in the allowlist | `cat /var/lib/nixctl-bridge/allowlist.json` | Approve it in Discord |
| `"error": "timeout"` | Command ran longer than its limit | none | Run it by hand in a terminal |
| `"no such command"` | Program not in `/run/current-system/sw/bin` | `ls /run/current-system/sw/bin` | Install it through the config |
| Nothing answers on 8094 | Service down or port taken | `systemctl status nixctl-bridge.service --no-pager` and `ss -ltnp` | Restart it; find what holds the port |

## Remove it
1. Turn it off (above).
2. What stays: `/var/lib/nixctl-bridge` (token and allowlist).
3. To delete them:
```sh
rm -rf /var/lib/nixctl-bridge
```
(If that is refused, use `sudo`.)
4. To get it back: turn it on; a new token is made, and the allowlist starts empty if you deleted it.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
