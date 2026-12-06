# Nemotron Speech (live speech-to-text)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/nemotron-speech.nix` · **Last checked:** 2026-12-06

Nemotron Speech Streaming EN 0.6B turns speech into text, live or from a file. It is the "ears" for the voice assistant and runs on the RTX 3050, capped at 1.75 GB of VRAM so the display always has room.

## At a glance
| | |
|---|---|
| Address | none (loopback only). Browser playground: `http://127.0.0.1:8089` on the desktop itself |
| Local port | `127.0.0.1:8089` |
| Unit | `nemotron-speech.service` |
| Config | `modules/services/nemotron-speech.nix`, `packages/nemo-speech-cpp.nix`, `packages/gpu-vram-guard.nix` |
| Data | `/var/lib/nemotron-speech` (state folder; the model itself is in the Nix store) |
| Secrets | none (no key yet) |

## How it's set up
Sources: `modules/services/nemotron-speech.nix`, `packages/gpu-vram-guard.nix`, README section "Speech to text".

- Server: NeMo-Speech.cpp v0.3.0, `nemo-speech-cpp serve` with a generated YAML config. Host `127.0.0.1`, port 8089, 4 threads, uploads up to 100 MB, playground on, access log off.
- Model: `nemotron-speech-streaming-en-0.6b.q8_0.gguf` (730 MB), downloaded at build time from a pinned Hugging Face revision with a fixed hash. Q8_0 matches full precision (2.31% WER on LibriSpeech test-clean).
- Streaming chunks are 1.12 s (`rnnt_right_context = 13`, the most accurate setting); words arrive about a second behind speech. Batching is set for one person (4 stream slots, batches of 4) to keep VRAM down.
- The RTX 3050 also drives the display, so `gpu-vram-guard` runs it: it finds the card at PCI address `00000000:02:00.0` (name must contain "3050"), refuses to start unless 1,792 + 1,024 MiB is free, and every 2 seconds stops the server if it uses more than 1,792 MiB or if free VRAM on the card drops under 512 MiB. A stop exits 75: the unit stays failed, no restart loop.
- The unit runs with `DynamicUser` (a throwaway user), restarts 10 s after other failures, and gives up after 3 failed starts in 10 minutes until the next deploy or reboot. System RAM cap 3 GB.

## Hook it up
- Programs on this computer call it like OpenAI's transcription API. There is no key. Other devices cannot reach it.
- Endpoints: `POST /v1/audio/transcriptions` (whole files), `WS /v1/audio/transcriptions/realtime` (live 16 kHz PCM16 audio), `GET /health`, `GET /ready`, `GET /v1/models`, and the playground page on `/`.
- In this repo the `tts-check` workflow uses it to write down what [Jarvis's voice](jarvis-voice.md) said. Nothing else is wired to it yet.

## Use it
1. Task: try it in the browser. Why: the playground is the easiest way to see it work. Open `http://127.0.0.1:8089` in a browser on the desktop. What the page looks like is not confirmed from the config.
2. Task: find the model id. Why: file uploads name it. Check: one id is printed.
```sh
curl -s http://127.0.0.1:8089/v1/models
```
3. Task: transcribe a file (here `clip.wav` in the current folder; use your own file name). Why: proves file transcription works. Check: the answer contains the spoken words.
```sh
curl -s -F file=@clip.wav -F model="$(curl -s http://127.0.0.1:8089/v1/models | jq -r '.data[0].id')" http://127.0.0.1:8089/v1/audio/transcriptions
```
(`jq` is used here to pull out the id; if `jq` is not installed, copy the id from step 2 by hand.)

## Start, stop, restart
These ask for your password.
```sh
sudo systemctl restart nemotron-speech.service
```
```sh
sudo systemctl stop nemotron-speech.service
```
```sh
sudo systemctl start nemotron-speech.service
```
After the guard stopped it, or after 3 failed starts, clear the failed state first:
```sh
sudo systemctl reset-failed nemotron-speech.service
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
journalctl -u nemotron-speech.service -n 50 --no-pager
```
VRAM on the RTX 3050 (and the other card):
```sh
nvidia-smi
```
The guard's own lines in the journal start with `nemotron-speech:`, for example "... MiB free on ... starting with a 1792 MiB cap".

## Turn it on or off for good
The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md).

The line is in `hosts/nixos/default.nix`: `my.services.nemotron-speech.enable = true;`. This module is one file, so nixctl works for it.

1. Task: go to the repo clone on `staging`. Check: `git status` says "On branch staging".
```sh
cd /etc/nixos && git switch staging && git pull
```
2. Task: switch it. Why: nixctl edits the line for you. Check: `git diff` shows the line changed or removed.
```sh
nixctl disable services/nemotron-speech
```
(or `nixctl enable services/nemotron-speech`)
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
- `capMiB = 1792` (your 1.75 GB cap), `displayReserveMiB = 1024`, `displayFloorMiB = 512`.
- `streaming.rnnt_right_context = 13` (1.12 s chunks); `6` gives 0.56 s chunks, faster but less accurate.
- `batching.state_arena_slots = 4`, `max_batch_size = 4`.
- `http.max-upload-mb = 100`, `threads = 4`, `playground = true`.
- `port = 8089`.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Unit failed, journal: "only N MiB free on ..., need M MiB; not starting" | Not enough free VRAM on the 3050 at start (a game or other GPU app) | `nvidia-smi` | Close the GPU app, then `sudo systemctl reset-failed nemotron-speech.service` and start it |
| Unit failed: "using N MiB of VRAM, over the 1792 MiB cap" | Long uploads or many streams | journal | Send shorter files; restart as above |
| Unit failed: "only N MiB free ...; stopping to leave it to the display" | Something else needed the 3050's VRAM | `nvidia-smi` | Same as above once the card has room |
| Unit failed: "no GPU" or "is '...', not the expected 3050" | Card moved to another PCI address | `nvidia-smi -L` and `nvidia-smi --query-gpu=pci.bus_id,name --format=csv` | Update `displayGpuBusId` in the module |
| Down after 3 crashes | Start limit (3 in 10 minutes) | `systemctl status nemotron-speech.service --no-pager` | Read the journal, fix, `reset-failed`, start |
| Bad transcripts | Wrong audio format for realtime | none | Realtime wants 16 kHz PCM16 |

## Remove it
1. Turn it off (above).
2. What stays: `/var/lib/nemotron-speech` (because of DynamicUser it may actually live under `/var/lib/private/nemotron-speech`; that detail is systemd's, not from this repo) and the model in the Nix store until garbage collection (`nixctl clean`).
3. To get it back: turn it on; the model is fetched again if it was collected.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
