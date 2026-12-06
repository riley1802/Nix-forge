# Hermes agent

**Device:** Minty (`rileys-minty`, user `riley`) · **Installed by hand** (not Nix) · **Last checked:** 2026-12-06

Hermes is an AI agent you text through a chat app (you picked Discord) that runs tasks on Minty's terminal. Its gateway runs all the time; right now it can't reach a model (see below).

## At a glance
| | |
|---|---|
| Dashboard | http://127.0.0.1:58275 (Minty only; no sign-in) |
| Unit | `hermes-gateway.service` (user unit) → `~/.hermes/hermes-agent/.hermes/bin/hermes gateway run` |
| Version | v0.23.4 (git tag, commit 8fc0374, Nov 23) |
| Config | `~/.hermes/config.yaml` |
| Data | `~/.hermes` (memories, `kanban.db`, logs, skills), 3.7 GB |
| Secrets | `~/.hermes/.env`, `~/.hermes/auth.json` (paths only) |
| CLIs | `~/.local/bin/hermes`, `hermes-agent`, `hermes-acp` |

## How it's set up
- The unit sets `HERMES_HOME=~/.hermes`, `Restart=always`, `RestartSec=5`, and starts at login.
- **Model problem:** `config.yaml` uses provider `custom`, `base_url: http://localhost:8888/v1`, model `unsloth/flint-GGUF`. Port 8888 is Unsloth Studio, which is off, so Hermes has no model. To fix it, point it at [PolyStrata](polystrata.md): `base_url: http://127.0.0.1:8090/v1`, model `flint-40b-a2.5b-ud-q3_k_xl` (or Qwen4), and the PolyStrata key as its API key, then restart. That's a change; it hasn't been made.
- Its log on Dec 5 showed repeated "kanban dispatch: system memory pressure is elevated" warnings.

## Use it
Message it from Discord. Open the dashboard on Minty to watch tasks:
```sh
xdg-open http://127.0.0.1:58275
```
Check: the page loads (it says `AUTH_REQUIRED=false`, so anything on Minty can open it).

## Start, stop, restart
```sh
systemctl --user restart hermes-gateway
```
```sh
systemctl --user stop hermes-gateway
```

## Health and logs
```sh
systemctl --user status hermes-gateway --no-pager
```
```sh
journalctl --user -u hermes-gateway -n 50 --no-pager
```
```sh
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:58275/health
```
Check: `200`. `hermes --version` hung for 20 s in testing; use the git tag in `~/.hermes/hermes-agent` instead:
```sh
git -C ~/.hermes/hermes-agent describe --tags
```

## Turn it on or off for good
```sh
systemctl --user disable --now hermes-gateway
```
```sh
systemctl --user enable --now hermes-gateway
```

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| No replies, model errors in log | Model URL points at 8888 (off) | `grep base_url ~/.hermes/config.yaml` | Point it at PolyStrata, restart |
| Memory-pressure warnings | Minty low on RAM (with Qwen3.6 loaded, Minty used about 21 to 23 GB of its 30 GB RAM on Dec 6) | `free -h` | Unload PolyStrata's model or close apps |
| Dashboard won't load | Gateway stopped | `systemctl --user is-active hermes-gateway` | Restart it |

## Remove it
```sh
systemctl --user disable --now hermes-gateway
```
Delete `~/.config/systemd/user/hermes-gateway.service`, run `systemctl --user daemon-reload`, then delete `~/.hermes` only if you don't want its memories and task board.

## Tested
Ran read-only on Minty on Dec 6, 2026: `status`, `is-enabled`, the journal, `ss`, `curl /` and `/health` (200). `hermes --version` timed out. Not run: start/stop/restart, enable/disable, the config fix, `git describe`.
