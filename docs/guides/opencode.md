# opencode

**Device:** Minty (`rileys-minty`, user `riley`) · **Installed by hand** (not Nix) · **Last checked:** 2026-12-06

opencode is a terminal (and web) coding agent. On Minty it talks to your own models on [PolyStrata](polystrata.md): **Qwen4** for coding (the default), **Qwen3.6** for prose and **Flint**. Nothing leaves your tailnet.

**On the desktop** (since Dec 23, 2026) opencode 2.1.4 comes from Nix, with its config set by `OPENCODE_CONFIG` and limited to PolyStrata. It is the agent behind [T3 Code](t3code.md). Nothing below applies to it, except the model names.

## At a glance
| | |
|---|---|
| Binary | `~/.opencode/bin/opencode` v2.4.4 (`opencode2` there is a shortcut to the same program) |
| On PATH | Only in interactive terminals (`~/.bashrc` adds it). Scripts must use the full path. |
| Background server | `opencode serve --service`, http://127.0.0.1:49374, started Dec 4 by hand, **no systemd unit** |
| Model config | `~/.config/opencode/opencode.json` (mode 600) |
| Server password | `~/.config/opencode/service.json` (path only, never share it) |
| Models | `polystrata/qwen4-35b-a3b-ista-iq3xxs-q8t` (default; the old name `qwen4-35b-a3b-ud-q3_k_xl` still works), `polystrata/qwen3.6-35b-a3b-ud-q3_k_m` (prose), `polystrata/flint-40b-a2.5b-ud-q3_k_xl`, plus 8 context-size names (since Dec 7): the same names ending in `-32k`/`-64k`/`-128k` (Qwen3.6), `-64k`/`-128k`/`-256k` (Qwen4), `-64k`/`-128k` (Flint) |
| Model server | PolyStrata, https://rileys-minty.taile9f484.ts.net:8090/v1 (tailnet only) |
| API key | read from `~/.config/polystrata/api-key` at runtime, never written into the config |
| Logs | `~/.local/share/opencode/log/opencode.log` |

## How it's hooked up
`~/.config/opencode/opencode.json` holds this (no secret in it; the key is pulled from its file with `{file:...}`):

```json
{
  "$schema": "https://opencode.ai/config.json",
  "provider": {
    "polystrata": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "PolyStrata (Minty)",
      "options": {
        "baseURL": "https://rileys-minty.taile9f484.ts.net:8090/v1",
        "apiKey": "{file:~/.config/polystrata/api-key}"
      },
      "models": {
        "qwen4-35b-a3b-ista-iq3xxs-q8t": { "name": "Qwen4 (coding)" },
        "qwen3.6-35b-a3b-ud-q3_k_m": { "name": "Qwen3.6 (prose)" },
        "flint-40b-a2.5b-ud-q3_k_xl": { "name": "Flint" }
      }
    }
  },
  "model": "polystrata/qwen4-35b-a3b-ista-iq3xxs-q8t"
}
```

- `polystrata` is the provider name you type in front of a model (`polystrata/<model>`).
- `"model"` at the bottom is the default, so plain `opencode` opens on Qwen4.
- v2.4.4 uses this `provider` / `npm` / `options` layout. Newer opencode docs show a `providers` / `package` / `settings` layout; if an update ever stops loading the models, that's the first thing to check.
- The background server caches the config. **After any edit, run `opencode reload`** or it keeps the old settings.

## Use it
1. **Open a project.** `cd` into the folder you want it to work in, then run `opencode`.
   Why: opencode reads and edits files in the folder you start it from.
   Check: the bottom bar shows `qwen4-35b-a3b-ista-iq3xxs-q8t`.
2. **Ask it something.** Type your request and press Enter.
   Why: the first message of a session is slow. If the model is unloaded, PolyStrata loads it (about 15 s), then Qwen4 reads opencode's big system prompt (up to about 30 s).
   Check: a reply appears; later messages are much faster.
3. **One-shot from the shell (no UI):**
   ```sh
   opencode run "explain what this repo does in 3 lines"
   ```
   Check: the answer prints, the command exits.
4. **Web app instead of the terminal:** open http://127.0.0.1:49374 on Minty (asks for the password in `service.json`).

## Switch to Flint
- **Inside the terminal UI:** type `/models` (or press Ctrl+X, then M) and pick **Flint**. F2 cycles recent models.
- **For one shell run:**
  ```sh
  opencode run -m polystrata/flint-40b-a2.5b-ud-q3_k_xl "your prompt"
  ```
- **Make Flint the default:** change the `"model"` line in `opencode.json` to `polystrata/flint-40b-a2.5b-ud-q3_k_xl`, then `opencode reload`.

Check: the model name in the UI (or the `> build · <model>` line of `opencode run`) shows Flint.

PolyStrata keeps one model in GPU memory. Switching swaps models, so the first reply after a switch waits for the load. Anything else using PolyStrata (Hermes) also triggers swaps.

## Use Qwen3.6 for writing
- **Inside the terminal UI:** `/models`, pick **Qwen3.6 (prose)**.
- **One-shot:**
  ```sh
  opencode run -m polystrata/qwen3.6-35b-a3b-ud-q3_k_m "Write a short email to my professor asking for a 2-day extension"
  ```
Check: the model name shows `qwen3.6-35b-a3b-ud-q3_k_m`. Qwen3.6 is a writing model, not a coding one; keep Qwen4 for code. opencode's own thinking setting for it is untested. PolyStrata runs Qwen3.6 at 128K context and it reads pictures, but sending pictures from opencode is untested.

## Pick a context size
`/models` lists each model at set sizes too, with names like **Qwen3.6 (prose) 64K**. Same model, smaller or bigger context; see [PolyStrata context-size names](polystrata.md#context-size-names).
- **One-shot:** `opencode run -m polystrata/qwen4-35b-a3b-ista-iq3xxs-q8t-64k "your prompt"`
- Each entry in `opencode.json` carries `"limit": {"context": <size>, "output": 8192}`, because without it opencode assumes 32,000. A new size needs a matching entry, then `opencode reload`.
- Switching sizes reloads the model in PolyStrata, like switching models.

Check: the bottom bar shows the name with its size, e.g. `qwen4-35b-a3b-ista-iq3xxs-q8t-64k`.

## Run the Qwen4 guides prompt with it
`docs/prompts/qwen4-finish-user-guides.md` is meant for this setup:
```sh
cd ~ && opencode
```
Then paste everything below the `---` line of that prompt. opencode on Qwen4 can run shell commands and edit files, which the prompt needs.

## Your skills (how it knows you)

opencode loads Riley's skills from `~/.config/opencode/skills/` and the always-on profile from `~/.config/opencode/AGENTS.md`. Each is a symlink into the Nix-forge clone at `~/Nix-forge`, so a `git pull` there updates them; nothing to copy.

| What | Links to | Loads |
|---|---|---|
| `AGENTS.md` | `agent-skills/riley-core.md` | every session |
| `skills/working-with-riley` | `agent-skills/skills/working-with-riley` | when the task needs it |
| `skills/task-workflow` | `agent-skills/skills/task-workflow` | when the task needs it |
| `skills/pr-merge-flow` | `agent-skills/skills/pr-merge-flow` | when the task needs it |
| `skills/nixos-managing` | `agent-skills/skills/nixos-managing` | when the task needs it |

- **Update:** `cd ~/Nix-forge && git pull`. A new skill folder in `agent-skills/skills/` needs one more link: `bash ~/Nix-forge/minty/agent-skills/link-skills.sh` links every skill for opencode and Qwen Code (see [Agent skills](agent-skills.md); the table above shows the first four).
- **Check:** `ls -l ~/.config/opencode/skills/` shows the links; `opencode run "List the names of the skills you can load, names only."` should name all of them.
- **Remove:** `rm ~/.config/opencode/skills/<name>` (removes the link only; the repo copy stays).

## Start, stop, restart
The terminal UI starts when you run `opencode` and stops when you quit it (Ctrl+C, or `/exit`).

The background server has no unit, so it stops at reboot and doesn't come back by itself:
```sh
pgrep -af 'opencode serve'                         # is it running?
pkill -f 'opencode serve'                          # stop
~/.opencode/bin/opencode serve --service &         # start
```
Check: `pgrep` shows one `opencode serve --service` line.

Reload config without a restart:
```sh
opencode reload
```
Check: prints `Configuration reloaded`.

## Health and logs
```sh
~/.opencode/bin/opencode models | grep polystrata
```
Check: 11 lines: the three base names `polystrata/flint-40b-a2.5b-ud-q3_k_xl`, `polystrata/qwen3.6-35b-a3b-ud-q3_k_m`, `polystrata/qwen4-35b-a3b-ista-iq3xxs-q8t`, plus their 8 context-size names.

```sh
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:49374/
```
Check: `200` (server up).

```sh
tail -n 50 ~/.local/share/opencode/log/opencode.log
```
Shows what opencode did and any errors. For the model side, see PolyStrata's log: `journalctl --user -u polystrata -n 30`.

## Common problems
| Symptom | Cause | Fix |
|---|---|---|
| `opencode: command not found` | Script or non-interactive shell; only `~/.bashrc` adds it to PATH | Use `~/.opencode/bin/opencode`, or open a new terminal |
| Polystrata models missing from `opencode models` | Config not reloaded, or JSON typo | `opencode reload`; check the file with `python3 -m json.tool ~/.config/opencode/opencode.json` |
| 401 / unauthorized | Key file missing or changed | `ls -l ~/.config/polystrata/api-key` (must exist, mode 600); PolyStrata must use the same key |
| Connection refused / timeout | PolyStrata down, or Tailscale off | `systemctl --user status polystrata`; `tailscale status` |
| First reply takes ~50 s | Model loading plus reading opencode's system prompt | Normal on a fresh session; later replies are faster |
| Every reply is slow | Something else keeps swapping PolyStrata to Flint | Check `journalctl --user -u polystrata -n 30` for model switches |
| Edits to `opencode.json` ignored | Background server cached the old config | `opencode reload` |

## Undo the hookup / remove it
- **Remove only the PolyStrata hookup:** `rm ~/.config/opencode/opencode.json && opencode reload`. There was no config before this, so nothing to restore.
- **Remove opencode entirely:** stop it (`pkill -f 'opencode serve'`), then delete `~/.opencode`, `~/.config/opencode` and `~/.local/share/opencode`, and remove the PATH line for `~/.opencode/bin` from `~/.bashrc`.

## Tested
On Minty on Dec 6, 2026: `opencode reload` printed "Configuration reloaded"; `opencode models` listed both polystrata models; `opencode run -m polystrata/qwen4-35b-a3b-ud-q3_k_xl "Reply with exactly one line: hello from qwen4"` printed `hello from qwen4`, exit 0, in 53 s (including loading Qwen4 from idle; GPU went 243 → 7,279 MiB). Not tested: Flint through opencode, the web app on 49374, the terminal UI, the `/models` switch.

On Minty on Dec 6, 2026 (Qwen3.6 added): config backed up to `~/polystrata/config-backup/opencode.json.2026-12-06`; `opencode reload` printed "Configuration reloaded"; `opencode models | grep polystrata` showed three lines. Not tested: a chat with Qwen3.6 through opencode.

On Minty on Dec 7, 2026 (context-size names): backup `~/polystrata/config-backup/opencode.json.pre-ctx-2026-12-07`; 8 entries added with matching `limit.context`; default and the browse MCP block kept; JSON valid; `opencode models` lists 11 polystrata models. Not tested: a chat through opencode on the new sizes.
