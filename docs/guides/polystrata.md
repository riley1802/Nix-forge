# PolyStrata

**Device:** Minty (`rileys-minty`, user `riley`) · **Installed by hand** (not Nix) · **Last checked:** 2026-12-06

PolyStrata is the one local model server on Minty. It serves Qwen4 (coding) and Flint, one loaded at a time, through an OpenAI-style API that your other machines call over Tailscale.

## At a glance
| | |
|---|---|
| Address | https://rileys-minty.taile9f484.ts.net:8090 (tailnet only, through Tailscale Serve) |
| Local port | 127.0.0.1:8090 |
| Unit | `polystrata.service` (user unit: use `systemctl --user`) |
| Unit file | `~/.config/systemd/user/polystrata.service` → runs `~/polystrata/start-polystrata.sh` |
| App | `~/polystrata/PolyStrata/terminal` (git clone at commit df2c3ff, PolyStrata 0.2.20, engine 0.1.66) |
| Model configs | `strata-qwen4-ud-q3_k_xl.json`, `strata-flint-ud-q3_k_xl.json`, `strata-qwen36-ud-q3_k_m.json.off` (Qwen3.6, switched off) |
| Models | `~/polystrata/models` (hardlinks to Flint and Qwen4 Q3), `~/polystrata/data` |
| Settings | `~/.config/polystrata/settings.json`; saved configs in `~/polystrata/config-backup/` |
| Secret | `~/.config/polystrata/api-key` (mode 600) |

## How it's set up
- The unit restarts on failure after 15 s (`Restart=on-failure`, `RestartSec=15`), has `OOMScoreAdjust=500` so the kernel kills it before your desktop if memory runs out, and starts at login (`WantedBy=default.target`).
- Models: `qwen4-35b-a3b-ud-q3_k_xl` and `flint-40b-a2.5b-ud-q3_k_xl`, both with 262,144 tokens of context. Only one is in GPU memory at a time. Requests for the other model wait in a queue, then PolyStrata swaps. A loaded model unloads after 5 minutes idle.
- Sampling defaults (from `/props`): temperature 1.0, top_p 0.95, top_k 20, min_p 0.
- Tailscale Serve publishes port 8090 on the tailnet with HTTPS. Funnel is off, so the internet can't reach it. See [Tailscale](tailscale.md).
- The old Flint servers (`flint.service`, `unsloth-flint.service`) are off; see [Unsloth Studio and old Flint](unsloth-studio-and-flint.md).

## Hook it up
Any OpenAI-compatible app takes three things:
- **Base URL:** `https://rileys-minty.taile9f484.ts.net:8090/v1`
- **API key:** the contents of `~/.config/polystrata/api-key`, copied from Minty. Paste it into the app's key field; never commit it.
- **Model:** `qwen4-35b-a3b-ud-q3_k_xl` or `flint-40b-a2.5b-ud-q3_k_xl`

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
   Check: both models listed. A 401 means the key is wrong or missing.
3. **Send a chat.** Why: the real use. This loads the model onto the GPU (close games first).
   ```sh
   curl -s http://127.0.0.1:8090/v1/chat/completions -H "Authorization: Bearer $(cat ~/.config/polystrata/api-key)" -H 'Content-Type: application/json' -d '{"model":"qwen4-35b-a3b-ud-q3_k_xl","messages":[{"role":"user","content":"Say hi in five words."}]}'
   ```
   Check: a JSON answer with `choices`. The first request after an unload is slow while the model loads.
4. **Free the GPU now** instead of waiting 5 minutes.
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
