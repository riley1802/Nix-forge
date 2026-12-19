# Nemotron Speech (live speech-to-text)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/nemotron-speech/nemotron-speech.nix` · **Last checked:** 2026-12-19

**Status: OFF since Dec 19, 2026** (Riley's pick). The Cassini app now does its own speech-to-text on the phone with Moonshine v2, so nothing in the app uses this service. The module and its files (`/var/lib/nemotron-speech`) are kept. While it is off, an app that still streams audio to the hub (Cassini 0.5.1 and older) gets `stt_down` on a voice turn. The RTX 3050 has its roughly 3 GB back. To bring it back, set `my.services.nemotron-speech.enable = true` in `hosts/nixos/default.nix` and deploy. The rest of this guide describes it as it was while it ran.

Nemotron Speech Streaming EN 0.6B turns speech into text, live or from a file. It is the "ears" for the voice assistant. NeMo toolkit 3.0.0 runs on the RTX 3050 in float32 with about 0.16 s streaming chunks and a 3,072 MiB VRAM cap so the display keeps room.

## At a glance
| | |
|---|---|
| Address | none (loopback only) |
| Local port | `127.0.0.1:8089` |
| Unit | `nemotron-speech.service` |
| Config | `modules/services/nemotron-speech/nemotron-speech.nix`, `packages/gpu-vram-guard.nix` |
| Data | `/var/lib/nemotron-speech` (venv, logs; weights are a `.nemo` file in the Nix store) |
| Secrets | none (no key yet) |

## How it's set up
Sources: `modules/services/nemotron-speech/nemotron-speech.nix`, `packages/gpu-vram-guard.nix`, README section "Speech to text".

- Server: Python 3.12 venv from pinned `requirements.txt` (rebuilt when that file changes). `server.py` loads the NeMo cache-aware RNNT pipeline (float32, attention context `[70, 1]`). First start installs packages and loads weights; it can take several minutes.
- Model: full-precision `nemotron-speech-streaming-en-0.6b.nemo` from Hugging Face revision `ebe59e5a817142986528bbbee5dba8db7b38ed50` (~2.3 GB on disk). One live stream measured about 2,397 MiB for weights and 2,700 MiB at peak.
- Fixed user `nemotron-speech`, home `/var/lib/nemotron-speech`. Each start logs to `service.log` (the previous start is `service.log.1`), world-readable for the GitHub runner.
- The RTX 3050 also drives the display. `gpu-vram-guard` uses PCI `00000000:02:00.0`, requires the name to contain "3050", needs 3,072 + 1,024 MiB free to start, stops over the 3,072 MiB cap or when free VRAM drops under 512 MiB (exit 75, no restart loop).
- Endpoints on `127.0.0.1:8089` only: `GET /health` (up while the model loads), `GET /ready` (after load and warmup), `GET /v1/models`, `POST /v1/audio/transcriptions` (multipart, up to 100 MB), `WS /v1/audio/transcriptions/realtime`.
- Realtime websocket: first message JSON `{"type":"start","format":"opus"|"pcm16","sample_rate":16000}`; then binary audio (Opus: one 20 ms raw packet per message, no Ogg; PCM16: little-endian mono int16). Partial messages `{"type":"partial","text":"..."}`; client ends with `{"type":"stop"}`; server replies `{"type":"final","text":"..."}` and closes. A second stream while one is active gets `{"type":"error","error":"busy"}` and the socket closes. The server does not decide when the speaker stopped; the client sends `stop`.
- GitHub Actions workflow `stt-check` (manual, on this desktop) waits for `/ready`, gets a test wav from [Jarvis's voice](jarvis-voice.md), file-transcribes it, runs the realtime stream test, and checks the words `Riley` and `desktop` appear.

## Hook it up
- Programs on this computer call it like OpenAI's transcription API. There is no key. Other devices cannot reach it.
- In this repo, `tts-check` reads the model id from `/v1/models`; `stt-check` exercises file and stream transcription.

## Use it
1. Task: see if the process is listening. Why: `/health` answers before the model finishes loading. Check: `{"status":"ok"}`.
```sh
curl -s http://127.0.0.1:8089/health
```
2. Task: see if transcription is ready. Why: file and stream calls return 503 until warmup finishes. Check: `{"status":"ok"}`.
```sh
curl -s http://127.0.0.1:8089/ready
```
3. Task: read the model id. Why: uploads must name it. Check: one id in the list.
```sh
curl -s http://127.0.0.1:8089/v1/models
```
4. Task: transcribe a file (`clip.wav` in the current folder). Why: proves file mode. Check: JSON with the spoken words.
```sh
curl -s -F file=@clip.wav -F model="$(curl -s http://127.0.0.1:8089/v1/models | jq -r '.data[0].id')" http://127.0.0.1:8089/v1/audio/transcriptions
```

## Start, stop, restart
These ask for your password (`pkexec`).
```sh
pkexec systemctl restart nemotron-speech.service
```
```sh
pkexec systemctl stop nemotron-speech.service
```
```sh
pkexec systemctl start nemotron-speech.service
```
After the guard stops it (exit 75), clear the failed state first:
```sh
pkexec systemctl reset-failed nemotron-speech.service
```
Check:
```sh
systemctl is-active nemotron-speech.service
```

## Health and logs
GPU background: [NVIDIA and GPUs](nvidia-and-gpus.md).

```sh
curl -s http://127.0.0.1:8089/health
```
```sh
curl -s http://127.0.0.1:8089/ready
```
```sh
systemctl status nemotron-speech.service --no-pager
```
```sh
tail -n 80 /var/lib/nemotron-speech/service.log
```
```sh
tail -n 40 /var/lib/nemotron-speech/service.log.1
```
VRAM on both cards:
```sh
nvidia-smi
```
Each start logs who it runs as, mount flags, and "test map of a torch library with exec: ok" (or failed).

## Turn it on or off for good
The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md).

The line is in `hosts/nixos/default.nix`: `my.services.nemotron-speech.enable = true;`.

`nixctl enable/disable` build the wrong option name because the module lives in a folder (`my.services.nemotron-speech.nemotron-speech`). Edit the enable line by hand, the same way as [Jarvis's voice](jarvis-voice.md) and [Spark](spark.md).

1. Task: go to the repo clone on `staging`. Check: `git status` says "On branch staging".
```sh
cd /etc/nixos && git switch staging && git pull
```
2. Task: change `true` to `false` (or back) in `hosts/nixos/default.nix`. Check: `git diff` shows that line.
```sh
nano hosts/nixos/default.nix
```
3. Task: commit and push; `check.yml` builds it, `promote` moves `main`. Check: green run in the Actions tab.
```sh
git commit -am "nemotron-speech: off" && git push
```
4. Task: wait about a minute for Comin. Check:
```sh
systemctl is-active nemotron-speech.service
```
It needs `my.hardware.nvidia.enable = true`.

## Change its settings
No options besides `enable`; edit the module's `let` block through `staging`:
- `capMiB = 3072`, `reserveMiB = 1024`, `floorMiB = 512`.
- Streaming chunking: attention context `[70, 1]` (~0.16 s) in `server.py`, not a module knob.
- `requirements.txt` for Python packages; `cache_aware_rnnt.yaml` for the NeMo pipeline baseline (overridden in `server.py`).

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Unit failed, log: "only N MiB free ... need M MiB; not starting" | Not enough free VRAM on the 3050 at start | `nvidia-smi` | Close the GPU app, `pkexec systemctl reset-failed nemotron-speech.service`, start again |
| Unit failed: over the 3,072 MiB cap | Long upload or GPU pressure | `tail` of `service.log` | Shorter file; reset-failed and start when the card has room |
| Unit failed: free VRAM under 512 MiB | Display or another app needed VRAM | `nvidia-smi` | Same as above |
| Log: torch library "failed to map segment" | Old DynamicUser state dir on a noexec id-mapped mount | mount lines in `service.log` | Removing the old directory needs `pkexec` and is not done by this module |
| Realtime `busy` | Second stream while one is open | none | Wait for the first stream to finish |
| Bad transcripts | Wrong format (need opus packets or 16 kHz PCM16) | none | Match the `start` message format |

## Remove it
1. Turn it off (above).
2. What stays: `/var/lib/nemotron-speech` (venv and logs) and the model in the Nix store until garbage collection (`nixctl clean`).
3. To get it back: turn it on; the venv rebuilds if needed.

## Tested
Not every command re-run on 2026-12-15; behavior matches the deployed module and `stt-check`.