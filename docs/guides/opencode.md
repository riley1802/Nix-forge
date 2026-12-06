# opencode

**Device:** Minty · **Installed by hand** · **Last checked:** 2026-12-06

opencode is a terminal and web coding agent. One copy runs in the background as a server.

## At a glance
| | |
|---|---|
| Binary | `~/.opencode/bin/opencode` v2.4.4 (**not on PATH**) |
| Server | `opencode serve --service`, http://127.0.0.1:49374, started Dec 4 by hand, **no systemd unit** |
| Config | `~/.config/opencode/service.json` (holds the server password; path only) |

## Put it on PATH
```sh
echo 'export PATH="$HOME/.opencode/bin:$PATH"' >> ~/.bashrc && . ~/.bashrc
```
Check: `opencode --version` prints 2.4.4.

## Hook it up to PolyStrata
Add an OpenAI-compatible provider in opencode's config with base URL `http://127.0.0.1:8090/v1`, the key from `~/.config/polystrata/api-key`, and model `qwen4-35b-a3b-ud-q3_k_xl`. See opencode's provider docs for the exact file layout. Not set up.

## Use it
In a project folder: `opencode` (terminal UI). Or open http://127.0.0.1:49374 for the web app.

## Start, stop, restart
It has no unit, so it stops at reboot and doesn't come back.
```sh
pgrep -af 'opencode serve'
```
Stop: `pkill -f 'opencode serve'`. Start: `~/.opencode/bin/opencode serve --service &`. To make it permanent, write a user unit like PolyStrata's.

## Health and logs
```sh
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:49374/
```
Check: `200`. It has no journal; output goes to the terminal that started it.

## Remove it
Stop it, then delete `~/.opencode` and `~/.config/opencode`.

## Tested
Ran read-only on Minty on Dec 6, 2026: `~/.opencode/bin/opencode --version`, `ss`, `curl /` (200). Not run: PATH change, start/stop, provider setup.
