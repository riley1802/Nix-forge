# Qwen Code

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/dev/qwen-code.nix` · **Last checked:** 2026-12-08

Qwen Code is Qwen's own terminal coding agent. On the desktop it talks to **Qwen3.6** on Minty through [PolyStrata](polystrata.md), over Tailscale, and it has the same Android test tools as Claude Code, Cursor and agy (mobile-mcp and Maestro, see [Android app testing](android-testing.md)). So Qwen3.6 can install, look at, tap through and debug an app on the emulator or the Fold. Nothing leaves your tailnet.

## At a glance
| | |
|---|---|
| Command | `qwen` (a small wrapper around Qwen Code 0.26.0 from nixpkgs-unstable; it loads the key, then starts Qwen Code) |
| Setup command | `qwen-code-setup` (model settings and key), then `android-agents-setup` (phone tools and the testing skill) |
| Settings | `~/.qwen/settings.json` (yours; the setup commands change only their own entries and keep a `.bak`) |
| Model | `qwen3.6-35b-a3b-ud-q3_k_m` on PolyStrata, 128K context, reads pictures |
| Model server | https://rileys-minty.taile9f484.ts.net:8090/v1 (tailnet only) |
| API key | `~/.config/polystrata/api-key` on the desktop (mode 600), a copy of Minty's file. Read by `qwen` at each start, never written into the settings or the Nix store |
| Phone tools | MCP servers `mobile` and `maestro`, from `/etc/android-testing/mcp-servers.json` |
| Skill | `~/.qwen/skills/android-ui-testing/SKILL.md` (same text as `/etc/android-testing/GUIDE.md`) |
| Thinking | off (`my.dev.qwen-code.thinking = false`): much faster, see Tested |
| Usage statistics to Qwen's servers | off (`my.dev.qwen-code.usageStatistics = false`) |
| Unit | none; it runs only while you use it |

## How it's set up
- `modules/core/overlays.nix` takes `qwen-code` from nixpkgs-unstable (0.26.0; nixos-26.05 has 0.16.0, too old for this setup).
- `modules/dev/qwen-code.nix` installs `qwen` and `qwen-code-setup`, and `/etc/qwen-code/GUIDE.md` (this file).
- `hosts/nixos/default.nix`: `my.dev.qwen-code.enable = true;`
- `qwen-code-setup` adds this model entry to `~/.qwen/settings.json` (shown as Nix writes it):
  ```json
  {
    "modelProviders": { "openai": [ {
      "id": "qwen3.6-35b-a3b-ud-q3_k_m",
      "name": "Qwen3.6 on Minty (PolyStrata)",
      "envKey": "POLYSTRATA_API_KEY",
      "baseUrl": "https://rileys-minty.taile9f484.ts.net:8090/v1",
      "generationConfig": { "timeout": 600000, "maxRetries": 2, "contextWindowSize": 131072, "modalities": { "image": true },
        "extra_body": { "chat_template_kwargs": { "enable_thinking": false } } }
    } ] },
    "security": { "auth": { "selectedType": "openai" } },
    "model": { "name": "qwen3.6-35b-a3b-ud-q3_k_m" },
    "privacy": { "usageStatisticsEnabled": false }
  }
  ```
  `modalities.image` matters: without it Qwen Code swaps every screenshot for a text note, and the model is blind. `extra_body` is added to every request, and `chat_template_kwargs.enable_thinking: false` makes Qwen3.6 answer without its thinking step (it's left out when `thinking = true`). `security` and `model` are only set when the file has none, so a model you picked yourself stays.
- `android-agents-setup` adds `mcpServers.mobile` and `mcpServers.maestro` to the same file and copies the testing skill, when `qwen` is installed.
- How a screenshot reaches the model: mobile-mcp returns the picture in its tool result, and Qwen Code sends it to PolyStrata inside the `tool` message as an `image_url` part.

## Hook it up (once, after the deploy)
1. **Write the settings and fetch the key.** Why: Qwen Code needs to know where PolyStrata is, and the key to use it.
   ```sh
   qwen-code-setup
   ```
   Check: it ends with `RESULT: done` and says `OK   PolyStrata answers with this key`. If it says `MISS no key`, `ssh laptop` couldn't fetch the key from Minty; do step 2.
2. **Only if step 1 said MISS: paste the key by hand.** Why: the desktop needs its own copy of Minty's key file.
   1. Run this on the desktop. It waits for you to paste:
      ```sh
      mkdir -p ~/.config/polystrata && chmod 700 ~/.config/polystrata && (umask 077; cat > ~/.config/polystrata/api-key)
      ```
   2. On Minty, show the key and copy it: `cat ~/.config/polystrata/api-key`
   3. Paste it into the waiting desktop terminal, press Enter, then Ctrl+D.
   4. Run `qwen-code-setup` again. Check: `OK   PolyStrata answers with this key`.
3. **Add the phone tools.** Why: gives Qwen Code mobile-mcp, Maestro and the testing skill.
   ```sh
   android-agents-setup
   ```
   Check: a line `OK  /home/riley/.qwen/settings.json` and one for `.qwen/skills/android-ui-testing/SKILL.md`.
4. **Check the tools load.** Why: proves Qwen Code can start both servers.
   ```sh
   qwen mcp list
   ```
   Check: `mobile` and `maestro` listed as connected.

## Use it
- **Start it in a project:** `cd ~/path/to/app && qwen`. It opens a chat in the terminal.
- **Phone test example:** start the emulator first with `android-emu start`, then ask: "List the Android devices, open Settings on the emulator, take a screenshot and tell me what you see."
- **One-shot, no chat:** `qwen -p "List the Android devices and take a screenshot of the emulator"`. Add `--max-wall-time 10m` so it can't run forever.
- **Approvals:** by default it asks before each tool call. `--approval-mode auto-edit` approves file edits only; `--yolo` approves everything (don't use `--yolo` with the Fold, since the guide's "never without Riley's yes" list then has no one asking).
- **Switch model inside the chat:** `/model`.
- **Watch the screen yourself:** `scrcpy -s emulator-5554` for the emulator, or `scrcpy` with only the Fold plugged in.
- **The first answer is slow** when Qwen3.6 isn't loaded on Minty: PolyStrata loads it (about 10 to 20 s) and unloads it after 5 idle minutes. Qwen4 and Qwen3.6 can't be loaded at once, so a request waits if Minty is busy with Qwen4.

## Start, stop, restart
Nothing runs in the background. `qwen` starts when you run it and stops when you quit (`/quit` or Ctrl+C twice). PolyStrata on Minty is its own service: see [PolyStrata](polystrata.md).

## Health and logs
- **Is PolyStrata reachable with the key?**
  ```sh
  curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer $(cat ~/.config/polystrata/api-key)" https://rileys-minty.taile9f484.ts.net:8090/v1/models
  ```
  Check: `200`. `000` means Minty or Tailscale is down; `401` means the key is wrong.
- **Settings as Qwen Code sees them:** `jq '.modelProviders, .model, .mcpServers | keys?' ~/.qwen/settings.json`
- **MCP servers:** `qwen mcp list`
- **Logs:** Qwen Code keeps each session under `~/.qwen/` (chats are saved per project); run `qwen --debug` for verbose output in the terminal.

## Turn it on or off for good
In `hosts/nixos/default.nix`, set `my.dev.qwen-code.enable = true;` or `false;`, then push to `staging` (see [GitOps and deploys](gitops-and-deploys.md)). Off removes `qwen` and `qwen-code-setup`; `~/.qwen` and the key file stay until you delete them.

## Change its settings
All in `modules/dev/qwen-code.nix` (options under `my.dev.qwen-code`), then push and run `qwen-code-setup` again:
- `baseUrl`: PolyStrata's address.
- `model`: another PolyStrata name, for example `qwen3.6-35b-a3b-ud-q3_k_m-64k` for a 64K context. Only Qwen3.6 reads pictures.
- `thinking`: `true` lets Qwen3.6 think before each answer. Slower: 25 to 114 s a step in the Dec 8 test, against 0.1 to 15 s with it off.
- `usageStatistics`: `true` lets Qwen Code send usage statistics to Qwen's servers.

## Troubleshooting
| Symptom | Likely cause | Check | Fix |
|---|---|---|---|
| Qwen Code asks you to sign in or pick an auth type | settings have no model entry yet | `jq .modelProviders ~/.qwen/settings.json` | Run `qwen-code-setup` |
| `401` or "invalid API key" | wrong or missing key | the curl in Health | Copy the key again (Hook it up, step 2) |
| Connection refused, timeouts, `000` | Minty asleep, PolyStrata stopped, or Tailscale down | `tailscale ping rileys-minty` | Wake Minty; on Minty `systemctl --user status polystrata` |
| Model says it can't see the screen, or describes a picture wrongly | `modalities.image` missing, or the model isn't Qwen3.6 | `jq '.modelProviders.openai[] \| {id, generationConfig}' ~/.qwen/settings.json` | Run `qwen-code-setup` again; pick Qwen3.6 with `/model` |
| Each step takes 30 s or more | thinking is on, or Qwen3.6 was loading | `jq '.modelProviders.openai[].generationConfig.extra_body' ~/.qwen/settings.json` shows `enable_thinking: false` | Run `qwen-code-setup` again; set `thinking = false` |
| `mobile` or `maestro` missing in `qwen mcp list` | `android-agents-setup` not run since Qwen Code was installed | `jq '.mcpServers \| keys' ~/.qwen/settings.json` | Run `android-agents-setup` |
| No devices | emulator not started, or the Fold's USB debugging off | `adb devices` | `android-emu start`; see [Android app testing](android-testing.md) |

## Remove it
1. Turn it off (above) and deploy.
2. Optional, to delete your settings and chats: `rm -r ~/.qwen`. To delete the desktop's key copy: `rm ~/.config/polystrata/api-key`.

## Tested
- **Dec 8, 2026, from the cloud (no tailnet):** Qwen Code 0.26.0's npm package was read to confirm it has `modelProviders`, `modalities.image`, `~/.qwen/skills/`, that MCP screenshots go to OpenAI-style servers as an `image_url` part inside the `tool` message, and that `generationConfig.extra_body` is merged into every request. The settings merge (`jq`) was run on sample files: other providers, your own model choice and other settings stay.
- **Dec 8, 2026, on Minty, straight to PolyStrata** (a Python check, not Qwen Code itself; Qwen3.6, a `tap` tool, and a picture of the number 472):

  | Check | Thinking on | Thinking off |
  |---|---|---|
  | Tool call | pass, 25.1 s | pass, 15.2 s (likely includes loading the model) |
  | Tool call, streamed | pass, 106.1 s | pass, 0.4 s |
  | Picture in your message | timed out at 300 s | pass, 2.7 s |
  | Picture in a tool result (how screenshots arrive) | pass, 43.9 s, read "472" | pass, 0.9 s, read "472" |
  | Same, streamed | pass, 114.0 s | pass, 0.1 s |

  Riley picked thinking off. These are one-step checks; they don't show whether long phone flows go worse without thinking.
- **Not tested yet:** anything on the desktop itself (no deploy yet), `qwen mcp list`, a real phone test, the `ssh laptop` key copy.
