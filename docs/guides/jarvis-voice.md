# Jarvis's voice (Chatterbox TTS)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/jarvis-voice/jarvis-voice.nix` · **Last checked:** 2026-12-06

Text-to-speech for Jarvis: Chatterbox Turbo on the GTX 1660 SUPER, with an OpenAI-style speech API. You send it text, it sends back audio in a calm British butler voice (your pick by ear, Dec 1 2026).

## At a glance
| | |
|---|---|
| Address | none (loopback only, not on the tailnet) |
| Local port | `127.0.0.1:8092` |
| Unit | `jarvis-voice.service` |
| Config | `modules/services/jarvis-voice/jarvis-voice.nix`, `server.py`, `requirements.txt`, `voice.flac` (the voice clip) |
| Data | `/var/lib/jarvis-voice-tts/` (Python venv, `hf/` weights, `service.log`, `service.log.1`) |
| Secrets | none (no API key yet) |

## How it's set up
Sources: `modules/services/jarvis-voice/jarvis-voice.nix`, `modules/services/jarvis-voice/server.py`, `packages/gpu-vram-guard.nix`, `.github/workflows/tts-check.yml`, README section "Jarvis's voice".

- `jarvis-voice.service` runs as the fixed user `jarvis-voice` in `/var/lib/jarvis-voice-tts`.
- On start it moves the old `service.log` to `service.log.1`, then writes everything to a new `service.log` (readable without sudo, because the GitHub runner can't read the journal).
- Python packages come from PyPI into a uv venv in the state folder, pinned in `requirements.txt`. The venv is rebuilt only when that file changes. Weights for `ResembleAI/chatterbox-turbo` come from Hugging Face at a pinned revision, once. So the first start takes a few minutes.
- `gpu-vram-guard` runs it on the GTX 1660 SUPER only (by its UUID, name checked for "1660"), capped at 5,000 MiB of VRAM, with 256 MiB reserve at start and a 128 MiB free floor. The RTX 3050 (display) is never used.
- Measured on this card (Dec 1 2026): 0.6 s for the first sentence, 2.9 s for 10 s of speech, 3.4 GB VRAM at peak.
- Restart: on failure, every 60 seconds, with no start limit. A guard stop (exit 75) is not restarted. Memory cap 8 GB.
- The voice is `voice.flac`, a 6.6 s clip (24 kHz, 16-bit, mono) that Qwen3-TTS VoiceDesign made from a text description (no real person's voice). Chatterbox copies its timbre.
  - Description: "Male voice, low and steady, a touch of warmth, unhurried, crisp consonants, no robotic effect".
  - Seed 7103 (the third of three takes). Riley picked it by ear on Dec 17, 2026.
  - The text it speaks: "Good evening, Sir. Your build finished, two checks passed, and the third is still running. I'll let you know when it's done."
  - The earlier clip (a calm British AI butler, picked Dec 1, 11 s) is recoverable from git history.
- It cannot run together with [Spark](spark.md): both need the GTX 1660 SUPER, and the config refuses to build with both on.

## Hook it up
- Any program on this computer can call it like OpenAI's speech API: `POST http://127.0.0.1:8092/v1/audio/speech`. There is no key.
- In this repo nothing calls it yet except the `tts-check` workflow. Other devices cannot reach it (loopback only).
- API details: body `{"input": "...", "response_format": "mp3"}`. Formats: `mp3` (default), `wav`, `flac`, `opus`, `aac`, `pcm` (raw 24 kHz 16-bit mono). `model` and `voice` are accepted and ignored; `speed` is not supported. Up to 4,096 characters, spoken in pieces of whole sentences of up to 350 characters, one request at a time. Replies carry `X-Generation-Seconds` and `X-Audio-Seconds`.

## Use it
1. Task: check it is ready. Why: it answers 503 while loading. Check: `"status": "ok"`.
```sh
curl -s http://127.0.0.1:8092/health
```
2. Task: make a clip. Why: proves the voice works end to end. Check: `hello.mp3` appears in your current folder and is not empty (`ls -l hello.mp3`).
```sh
curl -s http://127.0.0.1:8092/v1/audio/speech -H 'Content-Type: application/json' -d '{"input": "Good evening, Riley.", "response_format": "mp3"}' -o hello.mp3
```
3. Task: listen. Open `hello.mp3` from the file manager with any audio player (which player is installed is not confirmed from the config).
4. Task: see timings. Why: shows how fast it is. Check: the two `x-` header lines.
```sh
curl -s -D - -o /dev/null http://127.0.0.1:8092/v1/audio/speech -H 'Content-Type: application/json' -d '{"input": "Shall I dim the lights?", "response_format": "wav"}'
```
5. Task: full check from GitHub. How: github.com, repo Nix-forge, Actions tab, workflow `tts-check`, "Run workflow". It speaks a test script, times it, has [Nemotron Speech](nemotron-speech.md) write down what it heard, and prints the clip as base64. Nothing is kept on the desktop.

## Start, stop, restart
These ask for your password.
```sh
sudo systemctl restart jarvis-voice.service
```
```sh
sudo systemctl stop jarvis-voice.service
```
```sh
sudo systemctl start jarvis-voice.service
```
Stopping frees its VRAM on the GTX 1660 SUPER. Check:
```sh
systemctl is-active jarvis-voice.service
```

## Health and logs
GPU background: [NVIDIA and GPUs](nvidia-and-gpus.md).

```sh
curl -s http://127.0.0.1:8092/health
```
```sh
curl -s http://127.0.0.1:8092/v1/models
```
```sh
systemctl status jarvis-voice.service --no-pager
```
```sh
tail -n 40 /var/lib/jarvis-voice-tts/service.log
```
```sh
tail -n 40 /var/lib/jarvis-voice-tts/service.log.1
```
```sh
journalctl -u jarvis-voice.service -n 50 --no-pager
```
VRAM use on both cards:
```sh
nvidia-smi
```
Each start also logs who it runs as, the mount flags of its folder, and "test map of a torch library with exec: ok" (or failed).

## Turn it on or off for good
The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md).

The line is in `hosts/nixos/default.nix`: `my.services.jarvis-voice.enable = true;`.

`nixctl enable/disable` do not work for this module (it lives in its own folder, so nixctl builds the wrong option name, and `nixctl map` shows it `off` even while it runs). Edit by hand:

1. Task: go to the repo clone on `staging`. Check: `git status` says "On branch staging".
```sh
cd /etc/nixos && git switch staging && git pull
```
2. Task: change `true` to `false` (or back). In nano: Ctrl+O, Enter, Ctrl+X. Check: `git diff` shows that line.
```sh
nano hosts/nixos/default.nix
```
3. Task: commit and push; `check.yml` builds it, `promote` moves `main`. Check: green run in the Actions tab.
```sh
git commit -am "jarvis-voice: off" && git push
```
4. Task: wait about a minute for Comin. Check:
```sh
systemctl is-active jarvis-voice.service
```
It needs `my.hardware.nvidia.enable = true`, and `my.services.spark.enable` must be `false`.

## Change its settings
There are no options besides `enable`. Everything is in the module's `let` block, changed through `staging` like any edit:
- `capMiB = 5000` (VRAM cap), `reserveMiB = 256`, `floorMiB = 128`.
- `gpu` (the 1660 SUPER's UUID from `nvidia-smi -L`).
- `revision` (the pinned Hugging Face revision of chatterbox-turbo).
- `port = 8092`.
- The voice: replace `modules/services/jarvis-voice/voice.flac` with another clip (24 kHz, 16-bit, mono FLAC, about 6 to 11 s).
- Python packages: `requirements.txt` (a change rebuilds the venv on the next start, a few minutes).

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| `/health` gives 503 `loading` for minutes | First start or new `requirements.txt`: installing packages and downloading weights | `tail -n 40 /var/lib/jarvis-voice-tts/service.log` | Wait; it says when the model is loaded |
| `/health` gives 503 `failed` | Model load error | same log, and `service.log.1` | Read the error; restart once it is fixed |
| Unit failed, log says "not starting" or "over the ... MiB cap" | `gpu-vram-guard` stopped it (exit 75, not restarted) | `nvidia-smi` | Free VRAM on the 1660 SUPER, then `sudo systemctl reset-failed jarvis-voice.service` and `sudo systemctl start jarvis-voice.service` |
| "failed to map segment from shared object" | The state folder is on a noexec mount (happened with the first DynamicUser deploy) | look for the "test map" line in `service.log` | The module already uses a fixed user and the fresh folder `/var/lib/jarvis-voice-tts`; if it comes back, check the mount lines the start logs |
| Build fails: "jarvis-voice and spark both need the GTX 1660 SUPER" | Spark turned on | `grep -n "spark.enable\|jarvis-voice.enable" /etc/nixos/hosts/nixos/default.nix` | Turn one off |
| Request error 400 | Empty input, over 4,096 characters, or unknown format | the error text | Fix the request |

## Remove it
1. Turn it off (above). The GTX 1660 SUPER is then free (for example for [Spark](spark.md)).
2. What stays: `/var/lib/jarvis-voice-tts` (venv and weights, several GB). Two old folders are also unused: `/var/lib/jarvis-voice` (about 6 GB, the first deploy's venv, owned by nobody) and `/var/lib/jarvis-voice-samples` (a few MB).
3. To delete for good (needs sudo):
```sh
sudo rm -rf /var/lib/jarvis-voice-tts
```
The two old ones can go any time:
```sh
sudo rm -rf /var/lib/jarvis-voice /var/lib/jarvis-voice-samples
```
4. To get it back: turn it on. Without the state folder, the first start reinstalls packages and downloads weights again (a few minutes).

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
