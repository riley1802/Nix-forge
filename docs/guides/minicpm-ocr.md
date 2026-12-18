# MiniCPM-OCR (document OCR)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/minicpm-ocr/minicpm-ocr.nix` · **Last checked:** 2026-12-17

**Status: ON once this change deploys.** Recognition runs on the GTX 1660 SUPER next to Jarvis's voice, with the Q6_K model, everything on the GPU, context 4,096, and the model unloaded after 5 idle minutes. The numbers come from a hand test on Dec 17, 2026 (below); the service itself has not run yet.

MiniCPM-OCR 1.0 turns document images and PDFs into Markdown. Recognition runs in llama.cpp on the GTX 1660 SUPER, with idle unload via `--sleep-idle-seconds`. Full pages go through OpenBMB's layout step first (PaddleX on the CPU), then the recognizer.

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

- `hosts/nixos/default.nix` sets `enable = true`, `gpu` (the 1660 SUPER's UUID), `gpuName = "1660"`, `capMiB = 1900`, `reserveMiB = 256`, `floorMiB = 384` and `idleSeconds = 300`. The module has no defaults for `gpu`, `gpuName`, `capMiB` and `idleSeconds` on purpose.
- Recognition: `llama-cpp-upstream` v0.8.0 `llama-server` on `127.0.0.1:8112` (default port), Q6_K main weights (630 MB) and the F16 4x mmproj (901 MB) from OpenBMB's Hugging Face repo, all layers (`-ngl 99`) and the image encoder on the GPU, `-c 4096`. A page is about 2,560 prompt tokens plus its text, so a very dense page can overflow 4,096. No DSpark draft: v0.8.0 could use `--spec-type draft-dspark`, but it adds about 0.33 GB of VRAM.
- `gpu-vram-guard` uses the UUID and name substring from the host file, plus `capMiB`, `reserveMiB` and `floorMiB` (module defaults 1,024 and 512; the host sets 256 and 384). Exit 75 stops recognition and is not restarted in a loop.
- Idle: `--sleep-idle-seconds` unloads the model and KV from RAM; the next parse request loads again. `GET /health` on the parse port does not wake a sleeping model.
- Parse: its sandbox is `ProtectSystem=strict` with `ReadWritePaths` set to the state dir (without that, `uv` could not make its cache and the unit restarted every 10 s on the first deploy). Fixed user `minicpm-ocr`, Python 3.12 uv venv in `/var/lib/minicpm-ocr/venv`, rebuilt when `requirements.txt` changes. CPU `paddlepaddle` only; layout does not use the recognition GPU's VRAM (OpenBMB's own instruction). The first start may download PP-DocLayout weights into the state dir.
- `parse.py` listens on `127.0.0.1:8113`: `GET /health` → `{"status":"ok"}`; `POST /v1/parse` with raw file bytes and header `X-Filename` (basename only) runs `minicpmvocr parse` and returns `{"markdown":"..."}`.
- Tailscale Serve publishes `https://nixos.taile9f484.ts.net:8112` (recognition) and `:8113` (parse) when enabled. The firewall opens both on `tailscale0` only.

### GPU picture on Dec 17, 2026 (from `nvidia-smi` during this work)
- **RTX 3050** — PCI `00000000:02:00.0`, UUID `GPU-d80211d0-ecb1-e279-4f4d-34c53d278895`, 6,144 MiB total; about 3,728 MiB used (Nemotron and the display), about 2,400 MiB free.
- **GTX 1660 SUPER** — PCI `00000000:85:00.0`, UUID `GPU-f2ae9716-6783-f900-4fed-c05b9cb3a6aa`, 6,144 MiB total. Earlier the same day [Jarvis's voice](jarvis-voice.md) was using about 4,045 MiB. At 15:54 local the voice unit exited 143 (SIGTERM); this change did not stop it. After that the card showed about 2 MiB used.
- Q6_K plus the F16 projector is about 1.5 GB of weights before KV cache.

### The test behind the numbers (Dec 17, 2026, by hand, not the service)
`llama-server` from `llama-cpp-upstream` v0.8.0, three pages (a plain text page and a table page from PDFs, and a photographed scan), VRAM read from `nvidia-smi` every 0.2 s.

| Setup | GPU | Load | Process VRAM peak | Card free (before, after load, lowest) | Seconds per page (plain, table, scan) |
|---|---|---|---|---|---|
| Q6_K, all on GPU, c4096 (this config) | 1660 SUPER, jarvis-voice resident | 3.2 s | 1,780 MiB | 2,566, 894, 786 | 10.0, 7.1, 6.6 |
| Q6_K, all on GPU, c4096 | 3050, Nemotron stopped by its own guard | 1.2 s | 1,724 MiB | 2,084, 3,048, 2,955 | 9.1, 5.4, 5.0 |
| Q8_0, encoder on CPU, c8192 | 3050 | 3.4 s | 1,018 MiB | 2,115, 1,094, 1,092 | 34.5, 30.4, 27.5 |
| Q8_0, encoder on CPU, c8192 | 1660 SUPER | 1.6 s | 1,006 MiB | 2,566, 1,562, 1,560 | 34.8, 31.6, 28.5 |

- On the 3050, loading Q6_K with Nemotron resident left under 416 MiB free, so Nemotron's own guard stopped it. That is why this config uses the 1660.
- Accuracy (character error rate): plain text 6.9% (mostly math wrapper marks, not wrong words), table 7.3% against the table part of the text layer (the text layer scrambles cell order), scan 0.23% against a hand transcription. Output text was identical in every setup.
- With the card holding jarvis-voice (3,178 MiB idle, 3,392 MiB while rendering), OCR at its 1,780 MiB peak leaves about 577 MiB free in the worst case, above the 384 MiB floor.

## What can be changed
All in `hosts/nixos/default.nix`: `capMiB` (peak was 1,780), `reserveMiB`, `floorMiB`, `idleSeconds` (300), and `enable`. The GPU is the 1660 SUPER because the 3050 cannot hold Nemotron and the model together.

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

1. Set `enable = true` in `hosts/nixos/default.nix` (or `false` to turn off).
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
| Log says the guard "gives no per-process VRAM figure" | Only on guard versions before Dec 18 2026: the first poll comes before the model has a CUDA context, so the message was a false alarm and the cap was enforced anyway | `journalctl -u minicpm-ocr.service` shows "watching the 1900 MiB cap" once the model is loaded | Nothing; the guard now says "watching the cap" and warns only if there is still no figure after 60 s |
| Parse 502 | `minicpmvocr` failed on the file | journal for `minicpm-ocr-parse` | Fix the input; error body has CLI tail lines |
| First start slow | venv install and layout weight download | journal | Wait; later starts are faster |

## Remove it
1. Set `enable = false` and deploy.
2. `/var/lib/minicpm-ocr` stays on disk until you remove it.

## Tested
The settings come from the by-hand test above. The service itself (guard, sleep and wake, the parse API) has not run on this machine yet; check `systemctl status minicpm-ocr.service` after the deploy.