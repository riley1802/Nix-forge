# PolyStrata

**Device:** Minty (`rileys-minty`, user `riley`) · **Installed by hand** (not Nix) · **Last checked:** 2026-12-06

PolyStrata is the one local model server on Minty. It serves Qwen4 (coding), Qwen3.6 (prose: anything a person reads) and Flint, one loaded at a time, through an OpenAI-style API that your other machines call over Tailscale.

## At a glance
| | |
|---|---|
| Address | https://rileys-minty.taile9f484.ts.net:8090 (tailnet only, through Tailscale Serve) |
| Local port | 127.0.0.1:8090 |
| Unit | `polystrata.service` (user unit: use `systemctl --user`) |
| Unit file | `~/.config/systemd/user/polystrata.service` → runs `~/polystrata/start-polystrata.sh` |
| App | `~/polystrata/PolyStrata/terminal` (git clone at commit df2c3ff, PolyStrata 0.2.20, engine 0.1.66) |
| Model configs | `strata-qwen4-ud-q3_k_xl.json`, `strata-flint-ud-q3_k_xl.json`, `strata-qwen36-ud-q3_k_m.json` (Qwen3.6, live since Dec 6) |
| Models | `~/polystrata/models` (hardlinks to Flint and Qwen4 Q3), `~/polystrata/data` (Qwen3.6: `data/models/qwen36-UD-Q3_K_M/`, 17.1 GB) |
| Settings | `~/.config/polystrata/settings.json`; saved configs in `~/polystrata/config-backup/` |
| Secret | `~/.config/polystrata/api-key` (mode 600) |

## How it's set up
- The unit restarts on failure after 15 s (`Restart=on-failure`, `RestartSec=15`), has `OOMScoreAdjust=500` so the kernel kills it before your desktop if memory runs out, and starts at login (`WantedBy=default.target`).
- Models and what each is for:

  | Model name | Use | Context | Idle unload (`idle_unload_s`) |
  |---|---|---|---|
  | `qwen4-35b-a3b-ud-q3_k_xl` | coding, developer work | 262,144 | 120 s (2 min) |
  | `qwen3.6-35b-a3b-ud-q3_k_m` | prose: reports, emails, explanations | 32,768 | 300 s (5 min) |
  | `flint-40b-a2.5b-ud-q3_k_xl` | general, on request | 262,144 | 300 s (5 min) |

  Idle values as read from the three configs on Dec 6, 2026. At startup the server log printed "unloads after 120.0 s", which matches Qwen4's line, so check the journal if you want to see which value it's using. Only one model is in GPU memory at a time. Requests for another model wait in a queue, then PolyStrata swaps (about 7 s from idle, 14 s from a loaded model).
- Sampling defaults (from `/props`): temperature 1.0, top_p 0.95, top_k 20, min_p 0.
- Tailscale Serve publishes port 8090 on the tailnet with HTTPS. Funnel is off, so the internet can't reach it. See [Tailscale](tailscale.md).
- The old Flint servers (`flint.service`, `unsloth-flint.service`) are off; see [Unsloth Studio and old Flint](unsloth-studio-and-flint.md).

## Hook it up
Any OpenAI-compatible app takes three things:
- **Base URL:** `https://rileys-minty.taile9f484.ts.net:8090/v1`
- **API key:** the contents of `~/.config/polystrata/api-key`, copied from Minty. Paste it into the app's key field; never commit it.
- **Model:** `qwen4-35b-a3b-ud-q3_k_xl`, `qwen3.6-35b-a3b-ud-q3_k_m` or `flint-40b-a2.5b-ud-q3_k_xl`
- **Qwen3.6 only:** add `"chat_template_kwargs": {"enable_thinking": false}` to the request body so it answers straight away without a thinking section.

On the desktop, Nod's model settings in Nix-forge are still empty (see [Nod](nod.md)); the Cassini hub's `flintUrl` isn't set either (see [Cassini hub](jarvis-hub.md)).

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
   curl -s http://127.0.0.1:8090/v1/chat/completions -H "Authorization: Bearer $(cat ~/.config/polystrata/api-key)" -H 'Content-Type: application/json' -d '{"model":"qwen4-35b-a3b-ud-q3_k_xl","messages":[{"role":"user","content":"Say hi in five words."}]}'
   ```
   Check: a JSON answer with `choices`. The first request after an unload is slow while the model loads.
   For prose, swap the model for `qwen3.6-35b-a3b-ud-q3_k_m` and add `"chat_template_kwargs":{"enable_thinking":false}` after the messages.
4. **Free the GPU now** instead of waiting for the idle unload.
   ```sh
   curl -s -X POST http://127.0.0.1:8090/unload -H "Authorization: Bearer $(cat ~/.config/polystrata/api-key)"
   ```
   Check: `curl -s http://127.0.0.1:8090/v1/status` shows `"loaded":false`, and `nvidia-smi` shows the memory freed.
5. **Web page:** open https://rileys-minty.taile9f484.ts.net:8090 in a browser on the tailnet. It shows status; it has no chat box.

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

## Troubleshooting
| Symptom | Likely cause | Check | Fix |
|---|---|---|---|
| Apps get 401 | Wrong or missing key | step 2 above | Copy the key file again |
| Very slow first answer | Model loading | `/v1/status` | Wait; normal after idle unload |
| Request hangs | Other model busy, queue | `curl -s http://127.0.0.1:8090/status` | Wait or unload |
| Out of GPU memory | A game or other app on the GPU | `nvidia-smi` | Close it, then retry |
| Can't reach the tailnet address | Tailscale or Serve | `tailscale serve status` | See [Tailscale](tailscale.md) |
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
- **Measured on Dec 5 (test):** about 108 tokens/s writing; reads prompts at 1,352 tokens/s (4K) to 1,976 tokens/s (15K); peak about 7.7 GB of the GPU's 8 GB. Context of 64K and 128K worked with real prompts; 256K fails on long prompts with an empty HTTP 200 answer (not enough VRAM). It's set to 32K. Full report: `~/prose-bench/REPORT-qwen36-polystrata.md` on Minty.
- **Measured on Dec 6 (live):** a one-sentence request, thinking off: HTTP 200 in 16.3 s including the load from idle, 71.6 tokens/s, no thinking in the reply; GPU 162 → 7,564 MiB. Qwen4 (HTTP 200, 15.5 s) and Flint (HTTP 200, 18.9 s) still answered afterwards.
- **Not tested:** whether the idle unload frees the GPU (skipped at your request), thinking on, prompts near 32K on the live config, requests over the Tailscale address.
