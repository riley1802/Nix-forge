# Fluid Speech Pro (speech-to-text for files)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/fluid-speech.nix` · **Last checked:** 2026-12-06

**Status: OFF.** It is in the config but switched off until you pick its GPU and VRAM cap. Fluid Speech Pro is the more accurate speech-to-text model, meant for transcribing files on demand; [Nemotron Speech](nemotron-speech.md) is the live one.

## At a glance
| | |
|---|---|
| Address | none (loopback only once on) |
| Local port | `127.0.0.1:8090` (once on) |
| Unit | `fluid-speech.service` (does not exist while off) |
| Config | `modules/services/fluid-speech.nix`, `packages/parakeet-cpp.nix`, `packages/gpu-vram-guard.nix`, `hosts/nixos/default.nix` |
| Data | `/var/lib/fluid-speech` (`cache/`), once on |
| Secrets | none |

## How it's set up
Sources: `modules/services/fluid-speech.nix`, `hosts/nixos/default.nix`, README section "Speech to text".

- `hosts/nixos/default.nix` has `my.services.fluid-speech.enable = false;` with the note "Off until Riley picks its GPU and VRAM cap".
- Once on: parakeet.cpp v0.6.1 server on `127.0.0.1:8090`, 4 threads, cache in `/var/lib/fluid-speech/cache`, run by `gpu-vram-guard` with the GPU and cap you choose. Throwaway user (`DynamicUser`), 4 GB RAM cap, restarts 10 s after a failure, gives up after 3 failed starts in 10 minutes. A guard stop exits 75 and is not restarted.
- Model: `fluid-speech-pro-q8_0.gguf` (Q8_0, 940 MB, Parakeet TDT, 25 European languages) from Hugging Face `FluidVoice-Labs/fluid-speech-pro-gguf`. Its hash in the module is a placeholder (`lib.fakeHash`): the first build after turning it on fails on purpose and prints the real hash. Nothing is downloaded while it is off.
- API (OpenAI-compatible): `POST /v1/audio/transcriptions`. A health URL is not listed in the module, so none is confirmed from the config.

## Hook it up
Nothing uses it yet. Once on, programs on this computer send audio files to `http://127.0.0.1:8090/v1/audio/transcriptions`. Other devices cannot reach it.

## Use it
Only once it is on. Transcribe a file (`clip.wav` here; use your own):
```sh
curl -s -F file=@clip.wav http://127.0.0.1:8090/v1/audio/transcriptions
```
Check: the answer holds the words. (Whether parakeet.cpp also wants a `model` field is not confirmed from the config.)

## Start, stop, restart
Only once it is on. These ask for your password.
```sh
sudo systemctl restart fluid-speech.service
```
```sh
sudo systemctl stop fluid-speech.service
```
```sh
sudo systemctl start fluid-speech.service
```
After a guard stop or 3 failed starts:
```sh
sudo systemctl reset-failed fluid-speech.service
```

## Health and logs
GPU background: [NVIDIA and GPUs](nvidia-and-gpus.md).

Confirm it is off:
```sh
systemctl is-active fluid-speech.service
```
(`inactive` while off.)
```sh
grep -n "fluid-speech" /etc/nixos/hosts/nixos/default.nix
```
Once on:
```sh
systemctl status fluid-speech.service --no-pager
```
```sh
journalctl -u fluid-speech.service -n 50 --no-pager
```
```sh
nvidia-smi
```

## Turn it on or off for good
The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md).

Turning it on needs three choices with no defaults, on purpose. Both cards are already busy: the GTX 1660 SUPER runs [Jarvis's voice](jarvis-voice.md) (cap 5,000 MiB of about 5.6 GiB free) and the RTX 3050 drives the display and runs [Nemotron Speech](nemotron-speech.md) (3,072 MiB cap plus 1 GiB kept free). So decide which card gets it and how much VRAM, and whether something else turns off.

1. Task: find the card ids. Why: the module wants the PCI bus id or UUID as `nvidia-smi` prints them. Check: two lines, one per card.
```sh
nvidia-smi --query-gpu=index,name,pci.bus_id,uuid,memory.used,memory.total --format=csv
```
2. Task: go to the repo clone on `staging`. Check: `git status` says "On branch staging".
```sh
cd /etc/nixos && git switch staging && git pull
```
3. Task: edit `hosts/nixos/default.nix`. Change the enable line to `true` and add the three settings under it. Example for the RTX 3050 (the values are examples, not a recommendation):
```sh
nano hosts/nixos/default.nix
```
```nix
my.services.fluid-speech.enable = true;
my.services.fluid-speech.gpu = "00000000:02:00.0";
my.services.fluid-speech.gpuName = "3050";
my.services.fluid-speech.capMiB = 2048;
```
Optional: `reserveMiB` (default 1024, VRAM that must be free on top of the cap at start; lower on a card with no display) and `floorMiB` (default 512; it is stopped if free VRAM drops under this). Check: `git diff`.
4. Task: commit and push. Why: the first build fails on purpose and prints the model's real hash. Check: the `check.yml` run fails with a hash mismatch showing `got: sha256-...`.
```sh
git commit -am "fluid-speech: on" && git push
```
5. Task: put the real hash in `modules/services/fluid-speech.nix`, replacing `hash = lib.fakeHash;` with `hash = "sha256-...";` (the `got:` value). Commit and push again. Check: the run is green and `promote` moves `main`.
```sh
nano modules/services/fluid-speech.nix
```
6. Task: wait about a minute for Comin. Check:
```sh
systemctl is-active fluid-speech.service
```
`nixctl enable services/fluid-speech` also flips the line (it is a one-file module), but the three settings and the hash are still needed or the build fails.

To turn it off again: set the line back to `false` (or `nixctl disable services/fluid-speech`), commit, push.

## Change its settings
Options in `hosts/nixos/default.nix`: `gpu`, `gpuName`, `capMiB`, `reserveMiB`, `floorMiB`. Port 8090 and threads 4 are fixed in the module.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Build error: option `gpu` / `gpuName` / `capMiB` used but not defined | Turned on without the three choices | the `check.yml` log | Add them (step 3) |
| Build error: hash mismatch | Expected on the first build | the `check.yml` log, `got:` line | Step 5 |
| Unit failed: "not starting" or "over the ... MiB cap" | `gpu-vram-guard` stopped it | `journalctl -u fluid-speech.service -n 50 --no-pager` and `nvidia-smi` | Free VRAM or raise the cap; `reset-failed`, start |
| "is '...', not the expected ..." | `gpuName` doesn't match the card at `gpu` | `nvidia-smi -L` | Fix `gpu` or `gpuName` |

## Remove it
It is already off. Turning it off leaves `/var/lib/fluid-speech` (cache) and the model in the Nix store until `nixctl clean`. Deleting the module file removes it from the repo; git history keeps it.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
