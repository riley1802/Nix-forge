# PolyStrata

**Device:** Minty (`rileys-minty`, user `riley`) · **Installed by hand** (not Nix) · **Last checked:** 2026-12-23

PolyStrata is the one local model server on Minty. It serves Qwen4 (coding), Qwen3.6 (prose: anything a person reads) and Flint. Qwen4 and Qwen3.6 also read pictures. One model is loaded at a time, through an OpenAI-style API that your other machines call over Tailscale.

## At a glance
| | |
|---|---|
| Address | https://rileys-minty.taile9f484.ts.net:8090 (tailnet only, through Tailscale Serve) |
| Local port | 127.0.0.1:8090 |
| Unit | `polystrata.service` (user unit: use `systemctl --user`) |
| Unit file | `~/.config/systemd/user/polystrata.service` → runs `~/polystrata/start-polystrata.sh` |
| App | `~/polystrata/PolyStrata/terminal` (git clone at tag `v0.2.20-poly.17`, commit bac6c1c, engine 0.1.66; updated Dec 23, 2026, see [Updated to poly.17](#updated-to-poly17-dec-23-2026)) |
| Model configs | `strata-qwen4-ista-iq3xxs-q8t.json` (Qwen4, live since Dec 6; the old `strata-qwen4-ud-q3_k_xl.json.off` is kept for rollback), `strata-flint-ud-q3_k_xl.json`, `strata-qwen36-ud-q3_k_m.json` (Qwen3.6, live since Dec 6) |
| Models | `~/models/qwen4-ista/` (live Qwen4: ISTA main file + Unsloth Q8_0 table), `~/polystrata/models` (hardlinks to Flint and the old Qwen4 Q3, kept), `~/polystrata/data` (Qwen3.6: `data/models/qwen36-UD-Q3_K_M/`, 17.1 GB model + 0.9 GB `mmproj-F16.gguf` image reader) |
| Image reader | `~/polystrata/PolyStrata/terminal/engine-poly/strata-vision`, runs on the CPU (no GPU memory); Qwen3.6 and Qwen4; picture limit 1024 tokens (about 1,000 prompt tokens per picture) |
| Settings | `~/.config/polystrata/settings.json`; saved configs in `~/polystrata/config-backup/` |
| Secret | `~/.config/polystrata/api-key` (mode 600) |

## How it's set up
- The unit restarts on failure after 15 s (`Restart=on-failure`, `RestartSec=15`), has `OOMScoreAdjust=500` so the kernel kills it before your desktop if memory runs out, and starts at login (`WantedBy=default.target`).
- Models and what each is for:

  | Model name | Use | Context | Idle unload (`idle_unload_s`) |
  |---|---|---|---|
  | `qwen4-35b-a3b-ista-iq3xxs-q8t` (old name `qwen4-35b-a3b-ud-q3_k_xl` still works as an alias) | coding, developer work | 262,144 | 240 s (4 min, since Dec 9; every Qwen4 size) |
  | `qwen3.6-35b-a3b-ud-q3_k_m` | prose: reports, emails, explanations | 131,072 (since Dec 6) | 300 s (5 min) |
  | `flint-40b-a2.5b-ud-q3_k_xl` | general, on request | 262,144 | 300 s (5 min) |

  Context-size names (since Dec 7, 2026): pick a model at a set context by adding a size to its name. Same model files and settings, only the context differs.

  | Base name | Extra names (context) |
  |---|---|
  | `qwen3.6-35b-a3b-ud-q3_k_m` | `-32k` (32,768), `-64k` (65,536), `-128k` (131,072, same as the base name) |
  | `qwen4-35b-a3b-ista-iq3xxs-q8t` | `-64k` (65,536), `-128k` (131,072), `-256k` (262,144, same as the base name), `-512k` (524,288, since Dec 8), `-1m` (1,048,576, since Dec 8) |
  | `flint-40b-a2.5b-ud-q3_k_xl` | `-64k` (65,536), `-128k` (131,072) |

  Example: `qwen4-35b-a3b-ista-iq3xxs-q8t-64k`. The Qwen3.6 ones read pictures too. Each counts as its own model, so going from one size to another reloads the model (same wait as a swap). See [Context-size names](#context-size-names) below.

  Idle values as read from the three configs on Dec 6, 2026; Qwen4 changed to 240 s on Dec 9 (below). At startup the server log printed "unloads after 120.0 s", which matches Qwen4's line, so check the journal if you want to see which value it's using. Only one model is in GPU memory at a time. Requests for another model wait in a queue, then PolyStrata swaps (about 7 s from idle, 14 s from a loaded model).
- **Qwen4 idle unload, 240 s (your pick, Dec 9, 2026):** set in every live `strata-qwen4*.json` by `bash ~/Nix-forge/minty/polystrata/set-qwen4-idle-unload.sh` (from the repo, after the merge and a `git pull`). It copies each file to `~/polystrata/config-backup/<file>.pre-idle240-<date>` first, changes only `idle_unload_s`, refuses to run while the overnight agent is running, restarts PolyStrata, and ends with `RESULT: OK, Qwen4 unloads after 240 s idle (N configs)`. Another value: add it, e.g. `… set-qwen4-idle-unload.sh 600`. Undo: copy the backups back and `systemctl --user restart polystrata`. Why: a coding agent's turns can wait longer than 2 minutes on a slow command, and an unload in between means a reload (about 7 s) plus a full re-read of the conversation. Cost: Qwen4 holds about 7.7 GB of GPU memory for 4 minutes after its last request instead of 2.
- Sampling defaults (from `/props`): temperature 1.0, top_p 0.95, top_k 20, min_p 0.
- Tailscale Serve publishes port 8090 on the tailnet with HTTPS. Funnel is off, so the internet can't reach it. See [Tailscale](tailscale.md).
- The old Flint servers (`flint.service`, `unsloth-flint.service`) are off; see [Unsloth Studio and old Flint](unsloth-studio-and-flint.md).

## The Qwen4 files
Since Dec 6, 2026, Qwen4 is ISTA-DASLab's GSQ-RCO **IQ3_XXS** build with Unsloth's **Q8_0** lookup table (the n-gram "engram" table). You picked Q8_0 over Q5_1.

| | |
|---|---|
| Main file | `~/models/qwen4-ista/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-00001-of-00002.gguf` (15.5 GB, from Hugging Face `ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF`) |
| Table | `~/models/qwen4-ista/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-00002-of-00002.gguf` (21.8 GB, Unsloth `engram/Qwen4-35B-A3B-engram-Q8_0.gguf_file` from `unsloth/Qwen4-35B-A3B-GGUF`) |
| Config | `~/polystrata/PolyStrata/terminal/strata-qwen4-ista-iq3xxs-q8t.json`, with its own expert profile in `data/packs/qwen4-ista-iq3xxs-q8t/` |
| Start script | `~/polystrata/start-polystrata.sh`: its `--config` line points at the new config |
| Backups | `~/polystrata/config-backup/` `strata-qwen4-ud-q3_k_xl.json.pre-ista-2026-12-06`, `start-polystrata.sh.pre-ista-2026-12-06`, `opencode.json.pre-ista-2026-12-06` |

- **Why two files:** the table is the build's second file. The table read is one row per token from system RAM, so it takes no GPU memory; a bigger table needs more RAM, not more VRAM.
- **How the table was fitted:** Unsloth's table files come numbered as their own file, so the header is stamped as "file 2 of 2" with Unsloth's `set_split.py`, then renamed next to the main file:

  ```bash
  python3 set_split.py Qwen4-35B-A3B-engram-Q8_0.gguf_file 2 2
  mv Qwen4-35B-A3B-engram-Q8_0.gguf_file ~/models/qwen4-ista/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-00002-of-00002.gguf
  ```
  Check: `ls -l ~/models/qwen4-ista/` shows both `-00001-` and `-00002-of-00002.gguf`.
- **Old Qwen4:** Unsloth UD-Q3_K_XL with its bundled IQ4_NL table; files kept in `~/polystrata/models`, config kept as `.off`.

### Roll back to the old Qwen4
1. Task: put the old start script back. Why: it points `--config` at the old Qwen4. Check: `grep -- --config ~/polystrata/start-polystrata.sh` shows `strata-qwen4-ud-q3_k_xl.json`.
   ```bash
   cp ~/polystrata/config-backup/start-polystrata.sh.pre-ista-2026-12-06 ~/polystrata/start-polystrata.sh
   ```
2. Task: swap which config is on. Why: PolyStrata only loads configs ending in `.json`. Check: `ls ~/polystrata/PolyStrata/terminal/strata-qwen4*` shows the old one as `.json`, the new one as `.off`.
   ```bash
   cd ~/polystrata/PolyStrata/terminal
   mv strata-qwen4-ud-q3_k_xl.json.off strata-qwen4-ud-q3_k_xl.json
   mv strata-qwen4-ista-iq3xxs-q8t.json strata-qwen4-ista-iq3xxs-q8t.json.off
   ```
3. Task: put opencode's config back. Why: it names the new model. Check: `opencode models` lists `polystrata/qwen4-35b-a3b-ud-q3_k_xl`.
   ```bash
   cp ~/polystrata/config-backup/opencode.json.pre-ista-2026-12-06 ~/.config/opencode/opencode.json
   ```
4. Task: restart. Check: `/v1/models` lists `qwen4-35b-a3b-ud-q3_k_xl` and a short request to it returns HTTP 200.
   ```bash
   systemctl --user restart polystrata && opencode reload
   ```

## Hook it up
Any OpenAI-compatible app takes three things:
- **Base URL:** `https://rileys-minty.taile9f484.ts.net:8090/v1`
- **API key:** the contents of `~/.config/polystrata/api-key`, copied from Minty. Paste it into the app's key field; never commit it.
- **Model:** `qwen4-35b-a3b-ista-iq3xxs-q8t` (or the old name `qwen4-35b-a3b-ud-q3_k_xl`), `qwen3.6-35b-a3b-ud-q3_k_m` or `flint-40b-a2.5b-ud-q3_k_xl`
- **Qwen3.6 only:** add `"chat_template_kwargs": {"enable_thinking": false}` to the request body so it answers straight away without a thinking section.
- **Pictures (Qwen3.6 and Qwen4):** send them the OpenAI way, as an `image_url` content part with a `data:image/jpeg;base64,...` URI. Flint doesn't read pictures. In AnythingLLM pick the model `qwen3.6-35b-a3b-ud-q3_k_m` and attach the picture in the chat. If it asks for a context window, enter 131072 (Qwen3.6 runs at 128K). Each picture uses about 1,000 of those tokens.


## Use it
1. **Check it's up.** Why: it tells you the server answers before you blame an app. No key needed.
   ```sh
   curl -s http://127.0.0.1:8090/health
   ```
   Check: `{"status":"ok", ... "loaded":false|true}`.
2. **List models.** Why: confirms your key works and shows the exact model names.
   ```sh
   curl -s http://127.0.0.1:8090/v1/models -H "Authorization: Bearer $(cat ~/.config/polystrata/api-key)"
   ```
   Check: all three models listed. A 401 means the key is wrong or missing.
3. **Send a chat.** Why: the real use. This loads the model onto the GPU (close games first).
   ```sh
   curl -s http://127.0.0.1:8090/v1/chat/completions -H "Authorization: Bearer $(cat ~/.config/polystrata/api-key)" -H 'Content-Type: application/json' -d '{"model":"qwen4-35b-a3b-ista-iq3xxs-q8t","messages":[{"role":"user","content":"Say hi in five words."}]}'
   ```
   Check: a JSON answer with `choices`. The first request after an unload is slow while the model loads.
   For prose, swap the model for `qwen3.6-35b-a3b-ud-q3_k_m` and add `"chat_template_kwargs":{"enable_thinking":false}` after the messages.
4. **Send a picture to Qwen3.6.** Why: checks the image reader end to end, in the same format AnythingLLM uses. Swap `photo.jpg` for any picture.
   ```sh
   B=$(base64 -w0 photo.jpg); printf '{"model":"qwen3.6-35b-a3b-ud-q3_k_m","chat_template_kwargs":{"enable_thinking":false},"messages":[{"role":"user","content":[{"type":"text","text":"Describe this picture"},{"type":"image_url","image_url":{"url":"data:image/jpeg;base64,%s"}}]}]}' "$B" > /tmp/img-req.json; curl -s http://127.0.0.1:8090/v1/chat/completions -H "Authorization: Bearer $(cat ~/.config/polystrata/api-key)" -H 'Content-Type: application/json' -d @/tmp/img-req.json
   ```
   Check: `choices[0].message.content` describes your picture. HTTP 200 with a description that has nothing to do with the picture means the image wasn't read; see Troubleshooting.
5. **Free the GPU now** instead of waiting for the idle unload.
   ```sh
   curl -s -X POST http://127.0.0.1:8090/unload -H "Authorization: Bearer $(cat ~/.config/polystrata/api-key)"
   ```
   Check: `curl -s http://127.0.0.1:8090/v1/status` shows `"loaded":false`, and `nvidia-smi` shows the memory freed.
6. **Web page:** open https://rileys-minty.taile9f484.ts.net:8090 in a browser on the tailnet. It shows status; it has no chat box.

From another machine, swap `http://127.0.0.1:8090` for `https://rileys-minty.taile9f484.ts.net:8090`.

## Start, stop, restart
```sh
systemctl --user restart polystrata
```
```sh
systemctl --user stop polystrata
```
```sh
systemctl --user start polystrata
```
Check: `systemctl --user is-active polystrata` says `active`, then `/health` answers (give it a few seconds).

## Health and logs
```sh
systemctl --user status polystrata --no-pager
```
```sh
journalctl --user -u polystrata -n 50 --no-pager
```
```sh
curl -s http://127.0.0.1:8090/status
```
`/status` shows `busy` and how many requests are `queued`. Also useful: `/v1/status`, `/props`, `/metrics`, and `/metrics/prometheus` (Prometheus text). Log lines like "model unloaded; the next request loads it again" are normal.

## Turn it on or off for good
```sh
systemctl --user disable --now polystrata
```
```sh
systemctl --user enable --now polystrata
```
User units run only while you're logged in unless linger is on (`loginctl show-user riley -p Linger`).

## Change its settings
- Model choice and context: the `strata-*.json` files in the app folder. Rename a file to end in `.off` to hide that model; rename it back to bring it back. Restart after any change.
- Keep a copy in `~/polystrata/config-backup/` before editing.
- New key: write a new random string into `~/.config/polystrata/api-key` (keep mode 600), restart, then update every app that uses it.

## Context-size names
PolyStrata has no per-name context setting (`aliases` only adds names), so each size is its own config file next to its base, named base + size, for example `~/polystrata/PolyStrata/terminal/strata-qwen4-ista-iq3xxs-q8t-64k.json`. Each is a copy of the base config with only `model_name`, `display_name` and the `--max-context` number in `args` changed. They point at the same GGUF files, engine, picture reader and expert profile; nothing was copied. The old Qwen4 alias stays on the base Qwen4 name only.

- **Add another size:**
  1. Task: copy a base config under a new name. Why: one file per size. Check: `ls ~/polystrata/PolyStrata/terminal/strata-*` shows the new file.
     ```sh
     cd ~/polystrata/PolyStrata/terminal && cp strata-flint-ud-q3_k_xl.json strata-flint-ud-q3_k_xl-32k.json
     ```
  2. Task: in the new file, change `model_name` (add `-32k`), `display_name`, and the number after `"--max-context"` (here `32768`); delete any `aliases` line. Why: two configs can't claim the same name. Check: `python3 -m json.tool strata-flint-ud-q3_k_xl-32k.json` prints the file without an error.
  3. Task: restart and test. Check: `/v1/models` lists the new name, and a short request to it returns HTTP 200; `/v1/status` with it loaded shows the new context.
     ```sh
     systemctl --user restart polystrata
     ```
  4. Task: add it to opencode (see [opencode](opencode.md)).
- **Qwen4 at 512K and 1M (added Dec 8, 2026):** `strata-qwen4-ista-iq3xxs-q8t-512k.json` and `strata-qwen4-ista-iq3xxs-q8t-1m.json`, made the same way (only the three fields changed from the 256K file; no YaRN or other setting added). 512K is in the model lists of opencode, Qwen Code (and its phone page) and Zed since Dec 23, as an extra choice; the defaults didn't change. 1M is in none of them. Measured on Minty, Dec 8:

  | Size | Test | Result |
  |---|---|---|
  | 512K | ~480K-token prompt (479,896) with a code hidden in the middle | Found the code; reading the prompt took 2,003 s (about 33 min, about 240 tokens/s) |
  | 512K | 300-word answer | 57.7 tokens/s |
  | 512K | Peak memory | GPU 7,723 MiB, RAM 28,109 of 31,269 MiB, swap full (2,047 MiB) |
  | 1M | Load + ~8K-token prompt (7,696) | Loads (`/v1/status` shows 1,048,576); read 904 tokens/s, wrote 64.0 tokens/s |
  | 1M | Peak memory | GPU 7,679 MiB, RAM 27,424 MiB, swap full |

  Not tested: a prompt longer than ~480K at 1M, so treat anything past 512K as unproven. Swap was already full before both tests (other apps), so close big apps before a long run.
- **Remove one:** rename its file to end in `.off` (or delete it), then `systemctl --user restart polystrata`.
- **Undo all of them:** rename the 10 `strata-*-{32k,64k,128k,256k,512k,1m}.json` files to `.off`, copy `~/polystrata/config-backup/opencode.json.pre-ctx-2026-12-07` over `~/.config/opencode/opencode.json`, then `systemctl --user restart polystrata` and `opencode reload`.
- **Backups:** `~/polystrata/config-backup/*.pre-ctx-2026-12-07` (opencode.json, the three base configs and `start-polystrata.sh`; the last four weren't changed).

## Troubleshooting
| Symptom | Likely cause | Check | Fix |
|---|---|---|---|
| Apps get 401 | Wrong or missing key | step 2 above | Copy the key file again |
| Very slow first answer | Model loading | `/v1/status` | Wait; normal after idle unload |
| Request hangs | Other model busy, queue | `curl -s http://127.0.0.1:8090/status` | Wait or unload |
| Out of GPU memory | A game or other app on the GPU | `nvidia-smi` | Close it, then retry |
| Can't reach the tailnet address | Tailscale or Serve | `tailscale serve status` | See [Tailscale](tailscale.md) |
| Qwen3.6 ignores a picture or errors on one | Image reader missing or config lost its `vision` block | `grep -A8 '"vision"' ~/polystrata/PolyStrata/terminal/strata-qwen36-ud-q3_k_m.json` | Restore `~/polystrata/config-backup/` copy or re-run setup (see Qwen3.6 pictures below) |
| Small text in a picture misread | A picture becomes at most 1024 tokens on the CPU reader; text under about 9 px can still come out wrong | the `max_tokens` line in the `vision` block | Crop to the text, or raise `max_tokens` to 2048 (nearly all 7 px text right, about 44 s a picture) and restart |
| Service keeps restarting | Crash, often memory | `journalctl --user -u polystrata -n 100` | Free RAM, check the config you last changed |

The PolyStrata UI AppImage (not this server) ran at about 5 FPS on Minty on Dec 5; that's a separate app problem.

## Remove it
```sh
systemctl --user disable --now polystrata
```
```sh
sudo tailscale serve --https=8090 off
```
Then delete `~/.config/systemd/user/polystrata.service` and run `systemctl --user daemon-reload`. `~/polystrata` holds 64 GB (models included); delete it only if you're sure. Models also live in the Hugging Face cache (`~/.cache/huggingface`).

## Tested
Ran read-only on Minty on Dec 6, 2026: `status`, `is-enabled`, the journal, `/health`, `/v1/models` with the key (the check didn't record which header it used; `Authorization: Bearer` is the OpenAI standard), `/status`, `/v1/status`, `/props`, `/metrics`. Not run: the chat request, `/unload`, start/stop/restart, enable/disable (they change things or load a model). `/api-monitor` and `/api/expert-heat` return 404 on this setup.

### Qwen3.6 (prose model), Dec 2026
- **Turned on Dec 6, 2026:** `strata-qwen36-ud-q3_k_m.json.off` renamed to `.json`, and `"idle_unload_s": 300` added at its end. Backup of the old file: `~/polystrata/config-backup/strata-qwen36-ud-q3_k_m.json.off.2026-12-06`.
- **Turn it off again:** rename it back to `strata-qwen36-ud-q3_k_m.json.off`, then `systemctl --user restart polystrata`. Check: `/v1/models` lists two models, and a request naming Qwen3.6 gets HTTP 404.
- **Measured on Dec 5 (test):** about 108 tokens/s writing; reads prompts at 1,352 tokens/s (4K) to 1,976 tokens/s (15K); peak about 7.7 GB of the GPU's 8 GB. Context of 64K and 128K worked with real prompts; 256K fails on long prompts with an empty HTTP 200 answer (not enough VRAM). It went live at 32K (setup's default) and was raised to 128K on Dec 6 (see below). Full report: `~/prose-bench/REPORT-qwen36-polystrata.md` on Minty.
- **Measured on Dec 6 (live):** a one-sentence request, thinking off: HTTP 200 in 16.3 s including the load from idle, 71.6 tokens/s, no thinking in the reply; GPU 162 → 7,564 MiB. Qwen4 (HTTP 200, 15.5 s) and Flint (HTTP 200, 18.9 s) still answered afterwards.
- **Not tested:** whether the idle unload frees the GPU (skipped at your request), thinking on, prompts near 128K on the live config, requests over the Tailscale address.

### Qwen3.6 pictures, Dec 6, 2026
- **Turned on Dec 6, 2026** with PolyStrata's own setup, for Qwen3.6 only:
  ```sh
  cd ~/polystrata/PolyStrata && ./setup.sh --setup --family qwen36 --model UD-Q3_K_M --vision cpu --context 32768 --data-dir ~/polystrata/data --port 8090 --host 127.0.0.1 --yes --no-start --no-browser
  ```
  It kept the engine and the model file, downloaded only Unsloth's `mmproj-F16.gguf` (0.9 GB, from the same `unsloth/Qwen3.6-35B-A3B-MTP-GGUF` release as the model, checksum checked) and added this to `strata-qwen36-ud-q3_k_m.json`, keeping `idle_unload_s` 300 and the 32K context:
  ```json
  "vision": {"exe": ".../engine-poly/strata-vision", "mmproj": ".../qwen36-UD-Q3_K_M/mmproj-F16.gguf", "model": ".../Qwen3.6-35B-A3B-UD-Q3_K_M.gguf", "gpu": false, "max_tokens": 300, "threads": 8}
  ```
  `max_tokens` is now 1024 (see "Picture limit raised to 1024" below).
- **Why the CPU reader:** setup's default for cards under 15.5 GB. It uses no GPU memory, so context and writing speed stay as they were. A picture adds a few seconds at 300 and more at 1024 (whole picture requests took 20 to 25 s on Dec 6). `--vision gpu` would put it on the card for about 1.6 GB of VRAM.
- **Backups:** `~/polystrata/config-backup/strata-qwen36-ud-q3_k_m.json.pre-vision-2026-12-06` (and setup's own `strata-qwen36-ud-q3_k_m.json.bak`). Fingerprints before and after: `~/polystrata/vision-before.sha256`, `~/polystrata/vision-after.sha256`; only the Qwen3.6 config changed.
- **Turn pictures off again:** copy the `.pre-vision` backup over `strata-qwen36-ud-q3_k_m.json`, then `systemctl --user restart polystrata`. Check: a picture request gets no description.
- **Tested on Minty, Dec 6** (photo `/usr/share/backgrounds/linuxmint-wallpapers/jvasek_xmas_bokeh.jpg`, 3840x2160, sent as a base64 `image_url`):

  | Test | HTTP | Seconds | Tokens/s | Result |
  |---|---|---|---|---|
  | Picture, thinking off | 200 | 17.0 (includes loading the model) | 91.0 | Described blurred golden Christmas-tree lights on the right, purple-blue blur on the left: matches the photo |
  | Picture, no settings (as AnythingLLM sends) | 200 | 7.3 | 116.7 | Same description; thinking kept apart in `reasoning_content` |
  | Qwen3.6, text only | 200 | 7.8 | 108.7 | Correct answer |
  | Qwen4 / Flint | 200 / 200 | 19.2 / 19.0 | 45.6 / 49.8 | Correct answers, unchanged |

  Peak during the picture request: GPU 7,354 MiB of 8,192; system RAM 22,279 MiB used of 31,269 (10,249 before); PolyStrata's programs about 13.1 GB.
- **Not tested:** the curl in "Send a picture" above (its JSON was checked; the Minty test sent the same body from Python), AnythingLLM on the phone itself, pictures larger than 4K, a real phone screenshot, several pictures in one message, whether idle unload still frees the GPU with the reader on.

### Picture limit raised to 1024, Dec 6, 2026
- **What changed:** in `strata-qwen36-ud-q3_k_m.json`, the `vision` block's `"max_tokens": 300` became `"max_tokens": 1024` (one line; reader still on the CPU, `"gpu": false`), then `systemctl --user restart polystrata`. You picked it after the comparison below. `max_tokens` is a pixel budget: each token covers 32x32 pixels, so a larger picture is shrunk to fit.
- **Backup:** `~/polystrata/config-backup/strata-qwen36-ud-q3_k_m.json.pre-1024-2026-12-06` (the 300 version). New config sha256: `19e02b5812950322785f1b9d9e24057cc587a79bc0569c81833cdd670dc3f71c`. Qwen4, Flint, the engines and `start-polystrata.sh` unchanged.
- **Undo:** copy that backup over `strata-qwen36-ud-q3_k_m.json`, then `systemctl --user restart polystrata`. Check: `grep max_tokens ~/polystrata/PolyStrata/terminal/strata-qwen36-ud-q3_k_m.json` shows 300.
- **Cost:** every picture is now about 1,000 prompt tokens instead of about 300, so a 128K chat holds about 120 pictures (about 30 at the old 32K).
- **Comparison, Dec 6** (made-up 1920x1080 settings page with lines at 11, 9 and 7 px; one run each; times include loading the model, so they're rough; a line is right only if exact):

  | Limit | Seconds | Prompt tokens | 11 px | 9 px | 7 px |
  |---|---|---|---|---|---|
  | 300, CPU (old) | 19.4 | 304 | 9/14, made up a key | 3/16, made up lines | 0/15 |
  | 768, CPU | 16.9 | 748 | 14/14 | 14/16 | 7/15, mostly made up |
  | **1024, CPU (now)** | 24.6 | 1,036 | 13/14 | 15/16 | 12/15 |
  | 2048, CPU | 44.1 | 2,068 | 14/14 | 16/16 | 14/15 |
  | 1024, GPU reader | 15.9 | 1,036 | 14/14 | 16/16 | 12/15 |

  RAM stayed about 21 GB of 30 and the GPU peaked about 7.6 GB of 8 at every limit. Not measured: whether the GPU reader slows Qwen3.6's answers.
- **Tested live after the change, Dec 6:** `/v1/models` listed all 3 models about 4 s after the restart.

  | Test | HTTP | Seconds | Prompt tokens | Result |
  |---|---|---|---|---|
  | Fine-print page, thinking off | 200 | 25.0 (includes loading the model) | 1,036 | 11 px 13/14 (read KQ7 as KO7), 9 px 16/16, 7 px 12/15 |
  | Christmas-lights photo, no settings (as AnythingLLM sends) | 200 | 19.9 | 1,023 | Golden lights on the right, purple blur on the left: matches |
  | Text only | 200 | 3.8 | 21 | Correct answer |

  Peak: GPU 7,742 MiB of 8,192; RAM 21,309 MiB used of 31,269.

### Context raised to 128K, Dec 6, 2026
- **What changed:** in `strata-qwen36-ud-q3_k_m.json`, only `"--max-context", "32768"` in `args` became `"131072"`, then `systemctl --user restart polystrata`. Picture reader (1024, CPU) and `idle_unload_s` 300 unchanged. You picked 128K after the comparison below.
- **Why it was 32K:** PolyStrata setup's default (`docs/BACKENDS.md`: "The shared context menu offers 8K, 32K (default), 64K and 128K; `--context` overrides it."). Re-running setup with `--context 32768`, like the picture command above, puts it back to 32K, so pass `--context 131072` if you re-run it.
- **Backup:** `~/polystrata/config-backup/strata-qwen36-ud-q3_k_m.json.pre-128k-2026-12-06` (the 32K version). New config sha256: `980e8a2414cce5268a54a0f939854c41569abb28d8ce7af1e712113b2ed588a4`. Qwen4, Flint, `strata-poly`, `strata-vision` and `start-polystrata.sh` unchanged.
- **Undo:** copy that backup over `strata-qwen36-ud-q3_k_m.json`, then `systemctl --user restart polystrata`. Check: with Qwen3.6 loaded, `curl -s http://127.0.0.1:8090/v1/status -H "Authorization: Bearer $(cat ~/.config/polystrata/api-key)"` shows context 32768.
- **Comparison, Dec 6** (pictures on; one run each; thinking off; the short request was the first after each restart, so its first-token time includes loading):

  | Context | Short prompt tok/s | ~50K prompt: first token / tok/s | Photo tok/s | Peak GPU MiB | Peak RAM MiB |
  |---|---|---|---|---|---|
  | 32K | 85.3 | doesn't fit | 101.0 | 7,724 | 21,287 |
  | 64K | 85.3 | 27.9 s / 67.3 | 95.7 | 7,746 | 22,807 |
  | **128K (now)** | 85.3 | 28.0 s / 57.7 | 93.4 | 7,746 | 22,757 |
  | 256K | 83.6 | 27.9 s / 62.3 | 66.8 | 7,756 | 23,006 |

  At 256K a 179,439-token prompt worked (125 s to first token, 50.5 tok/s), but one of about 200K came back as HTTP 200 with an empty answer ("not enough VRAM to grow the attention cache"), so an app shows a blank reply. A prompt longer than the context gets a clear HTTP 400 ("leaves no room to answer in the context"); requests are never cut.
- **Tested live at 128K, Dec 6:** `/v1/models` lists 3 models; `/v1/status` reports context 131072.

  | Test | HTTP | Prompt tokens | First token, s | tok/s | Total, s | Result |
  |---|---|---|---|---|---|---|
  | Photo, no settings (as AnythingLLM sends) | 200 | 1,023 | 18.85 (includes loading and thinking) | 111.8 | 26.53 | Golden bokeh lights, green hint of a tree, purple background: matches |
  | Short text, thinking off | 200 | 102 | 0.44 | 96.4 | 2.38 | Sensible |
  | ~50K-token document, thinking off | 200 | 50,627 | 27.93 | 58.1 | 29.75 | Correct 3-sentence summary |

  Peak: GPU 7,756 MiB of 8,192; RAM 21,947 MiB used of 31,269.
- **Not tested:** long chats built from many turns, several pictures in a long chat, prompts between 50K and 128K on the live config, AnythingLLM itself.

### Qwen4 swapped to ISTA IQ3_XXS + Q8_0 table, Dec 6, 2026
- Both downloads matched Hugging Face's hashes before the table was stamped.
- After the switch: a request by the new name and one by the old name both returned HTTP 200; Qwen3.6 and Flint still answered; `opencode models` listed 3 polystrata models.
- Qwen3.6 config (`980e8a24…`) and Flint config (`8db6a2a9…`) unchanged. New config fingerprint `cce1f164…`, start script `aad969b7…`, opencode.json `7febc14f…`. No root needed.
- Not tested (skipped at your ask, to save usage): speed, memory, how much of the table stays in RAM, long prompts, coding quality. Qwen4 has no picture reader, same as before.

### Context-size names added, Dec 7, 2026
- 8 new configs; base configs and `start-polystrata.sh` unchanged. Fingerprints (first 8): Qwen3.6 32K `045ac8aa`, 64K `b8ae8511`, 128K `782bca3e`; Qwen4 64K `ca3f5a6a`, 128K `1e730e20`, 256K `b6e967b7`; Flint 64K `e7bca838`, 128K `014731ad`; opencode.json `73d847a4`. No root needed.
- **Tested:** all 12 names (8 new + 3 base + the old Qwen4 alias) answered a short prompt with HTTP 200, and after each request the engine reported the matching context (32768, 65536, 131072 or 262144). Flint at 128K loaded fine. The old alias loads the new Qwen4 at 262144.
- **Not tested (skipped at your ask, to save usage):** speed, long prompts on the new sizes, pictures on the Qwen3.6 sizes.

### Updated to poly.17, Dec 23, 2026
- **Why:** on poly.10, Qwen4 chats past about 75,000 tokens could turn into one repeated symbol or crash the engine (PolyStrata issue #444, fixed in poly.11).
- **How:** the clone sits on a release tag, so `./setup.sh --update` alone stops with "This folder is on a fixed release". The `v0.2.20-poly.17` tag was fetched from GitHub and checked out, then `STRATA_UPDATE_PULLED=1 ./setup.sh --update` (skips its own `git pull`) installed the new engine.
- **Settings:** all 13 model configs have the same content as before.
- **Tested:** all 14 names answered a short prompt. Three growing Qwen4 chats (two on the base name, one on `-256k`) reached about 117,000 tokens with normal replies, no crash, and recalled a code from the first message. Qwen3.6 and Qwen4 each described a simple test picture correctly. One short message on 512K worked from opencode and from Qwen Code.
- **Not tested:** long chats on Flint, Qwen3.6 or Qwen4's 512K and 1M names; 512K from Zed; the rollback script. The bug wasn't reproduced on poly.10 first.
- **Back to poly.10:** `~/polystrata/backup-poly10-2026-12-23/rollback-to-poly10.sh` (works while that backup folder exists). App settings from before 512K was added: `~/polystrata/config-backup/*.pre-512k-2026-12-23`.
