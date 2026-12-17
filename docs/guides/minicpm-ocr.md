# MiniCPM-OCR (document OCR)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/minicpm-ocr/minicpm-ocr.nix` · **Last checked:** 2026-12-17

**Status: OFF.** The module is in the config with `my.services.minicpm-ocr.enable = false`. It was not run on this machine: the recognition GPU, VRAM cap, and idle unload time are not chosen, and the weights were not started.

MiniCPM-OCR 1.0 turns document images and PDFs into Markdown. Recognition runs in llama.cpp on a GPU you pick, with idle unload via `--sleep-idle-seconds`. Full pages go through OpenBMB's layout step first (PaddleX on the CPU), then the recognizer.

## At a glance
| | |
|---|---|
| Address | tailnet HTTPS on parse API once on (`https://nixos.taile9f484.ts.net:8113`); recognition is loopback |
| Local ports | `127.0.0.1:8112` (llama-server), `127.0.0.1:8113` (parse API) |
| Units | `minicpm-ocr.service`, `minicpm-ocr-parse.service` |
| Config | `modules/services/minicpm-ocr/`, `packages/llama-cpp-upstream.nix`, `packages/gpu-vram-guard.nix`, `hosts/nixos/default.nix` |
| Data | `/var/lib/minicpm-ocr` (venv, cache, work, Hugging Face and Paddle layout downloads) |
| Secrets | none |

## How it's set up
Sources: `modules/services/minicpm-ocr/minicpm-ocr.nix`, `packages/llama-cpp-upstream.nix`, README section "Document OCR".

- `hosts/nixos/default.nix` has `my.services.minicpm-ocr.enable = false` until you set `gpu`, `gpuName`, `capMiB`, and `idleSeconds` in that file (no defaults on purpose).
- Recognition: `llama-cpp-upstream` v0.8.0 `llama-server` on `127.0.0.1:8112` (default port), Q8_0 main weights and F16 mmproj from OpenBMB's Hugging Face repo (about 1.7 GB on disk before KV). No DSpark draft: v0.8.0 could use `--spec-type draft-dspark`, but DSpark adds about 0.33 GB of VRAM and the GPU is not chosen yet.
- `gpu-vram-guard` uses the PCI bus id or UUID and name substring you set, plus `capMiB`, `reserveMiB` (default 1,024), and `floorMiB` (default 512). Exit 75 stops recognition and is not restarted in a loop.
- Idle: `--sleep-idle-seconds` unloads the model and KV from RAM; the next parse request loads again. `GET /health` on the parse port does not wake a sleeping model.
- Parse: fixed user `minicpm-ocr`, Python 3.12 uv venv in `/var/lib/minicpm-ocr/venv`, rebuilt when `requirements.txt` changes. CPU `paddlepaddle` only; layout does not use the recognition GPU's VRAM (OpenBMB's own instruction). The first start may download PP-DocLayout weights into the state dir.
- `parse.py` listens on `127.0.0.1:8113`: `GET /health` → `{"status":"ok"}`; `POST /v1/parse` with raw file bytes and header `X-Filename` (basename only) runs `minicpmvocr parse` and returns `{"markdown":"..."}`.
- Tailscale Serve publishes `https://nixos.taile9f484.ts.net:8112` (recognition) and `:8113` (parse) when enabled. The firewall opens both on `tailscale0` only.

### GPU picture on Dec 17, 2026 (from `nvidia-smi` during this work)
- **RTX 3050** — PCI `00000000:02:00.0`, UUID `GPU-d80211d0-ecb1-e279-4f4d-34c53d278895`, 6,144 MiB total; about 3,728 MiB used (Nemotron and the display), about 2,400 MiB free.
- **GTX 1660 SUPER** — PCI `00000000:85:00.0`, UUID `GPU-f2ae9716-6783-f900-4fed-c05b9cb3a6aa`, 6,144 MiB total. Earlier the same day [Jarvis's voice](jarvis-voice.md) was using about 4,045 MiB. At 15:54 local the voice unit exited 143 (SIGTERM); this change did not stop it. After that the card showed about 2 MiB used.
- Q8 main model plus the F16 projector is about 1.7 GB of weights before KV cache.

## What Riley still has to set
In `hosts/nixos/default.nix` (same file as the enable line):

1. `my.services.minicpm-ocr.gpu` — PCI bus id or UUID as `nvidia-smi` prints it.
2. `my.services.minicpm-ocr.gpuName` — substring of that card's name (guard check).
3. `my.services.minicpm-ocr.capMiB` — VRAM cap for recognition.
4. `my.services.minicpm-ocr.idleSeconds` — idle seconds before llama.cpp unloads the model.
5. `my.services.minicpm-ocr.enable = true;`

Do not turn it on by guessing the GPU or idle time.

## Hook it up
Programs on this computer or on the tailnet (once on) call the parse API. There is no API key. Recognition stays on loopback; other devices reach the parse port through Tailscale Serve.

## Use it
Only once it is on.

1. Task: check the parse service without waking the recognizer. Why: layout can be up while llama.cpp is asleep.
```sh
curl -s http://127.0.0.1:8113/health
```
Check: `{"status":"ok"}`.

2. Task: turn a document into Markdown (`scan.pdf` in the current folder). Why: Cassini's OCR step. Send the raw bytes and a safe basename.
```sh
curl -s -X POST http://127.0.0.1:8113/v1/parse \
  -H 'X-Filename: scan.pdf' \
  --data-binary @scan.pdf
```
Check: JSON with a `markdown` field (a failed CLI returns 502 and the last lines of the tool, not the document).

On the tailnet (after Serve is on):
```sh
curl -s https://nixos.taile9f484.ts.net:8113/health
```
Recognition (if you need the raw llama endpoint): `https://nixos.taile9f484.ts.net:8112`.

## Start, stop, restart
These ask for your password (`pkexec`).
```sh
pkexec systemctl restart minicpm-ocr.service minicpm-ocr-parse.service
```
```sh
pkexec systemctl stop minicpm-ocr.service minicpm-ocr-parse.service
```
```sh
pkexec systemctl start minicpm-ocr.service minicpm-ocr-parse.service
```
After the guard stops recognition (exit 75):
```sh
pkexec systemctl reset-failed minicpm-ocr.service
```

## Health and logs
GPU background: [NVIDIA and GPUs](nvidia-and-gpus.md).

```sh
curl -s http://127.0.0.1:8113/health
```
```sh
systemctl status minicpm-ocr.service minicpm-ocr-parse.service --no-pager
```
```sh
journalctl -u minicpm-ocr.service -u minicpm-ocr-parse.service -n 80 --no-pager
```
```sh
nvidia-smi
```

## Turn it on or off for good
The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md).

1. Set the four options and `enable = true` in `hosts/nixos/default.nix` (or `false` to turn off).
2. Commit, push, wait for CI and Comin.
3. It needs `my.hardware.nvidia.enable = true`.

## Change its settings
- Ports: `my.services.minicpm-ocr.port` (default 8112), `parsePort` (default 8113).
- Guard reserves: `reserveMiB`, `floorMiB`.
- Python pins: `modules/services/minicpm-ocr/requirements.txt`.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Recognition failed, log from gpu-vram-guard | Wrong GPU, name, or not enough VRAM | `nvidia-smi` | Fix `gpu` / `gpuName` / `capMiB`, reset-failed, start again |
| Parse 502 | `minicpmvocr` failed on the file | journal for `minicpm-ocr-parse` | Fix the input; error body has CLI tail lines |
| First start slow | venv install and layout weight download | journal | Wait; later starts are faster |

## Remove it
1. Set `enable = false` and deploy.
2. `/var/lib/minicpm-ocr` stays on disk until you remove it.

## Tested
Not run on 2026-12-17: GPU, idle seconds, and model load were intentionally not chosen for this change.