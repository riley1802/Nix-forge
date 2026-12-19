# NVIDIA driver and GPUs

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/hardware/nvidia.nix` · **Last checked:** 2026-12-06

The desktop has two NVIDIA cards (6 GB each) plus Intel's built-in graphics. This module installs NVIDIA's proprietary driver. This guide also says which service uses which card and how to see what is using VRAM.

## At a glance
| | |
|---|---|
| Address | none (hardware driver) |
| Local port | none |
| Unit | none of its own (kernel driver, loaded at boot because the desktop's X server setting uses `nvidia`) |
| Config | `modules/hardware/nvidia.nix`; per-card choices in the service modules listed below |
| Data | none |
| Secrets | none |

## How it's set up
Source files: `modules/hardware/nvidia.nix`, `modules/desktop/plasma.nix`, `modules/services/nemotron-speech/nemotron-speech.nix`, `modules/services/jarvis-voice/jarvis-voice.nix`, `modules/services/spark.nix`, `modules/services/fluid-speech.nix`, `modules/services/immich.nix`, `modules/services/message-router/message-router.nix`, `modules/services/arr/jellyfin.nix`, `modules/core/github-runner.nix`, `packages/gpu-vram-guard.nix`, `README.md`, `nix-agent.md`.

Driver settings (`modules/hardware/nvidia.nix`):
- On/off line: `my.hardware.nvidia.enable = true;`.
- Package: `nvidiaPackages.stable` for the running kernel. `open = false` (NVIDIA's closed kernel module). `modesetting.enable = true`.
- `powerManagement.enable = false` on purpose (Dec 4): it only saves GPU memory across suspend and hibernate, and nothing here sets up sleep.
- `videoAcceleration = true` (Dec 4): adds the VA-API driver so browsers and players can decode video on the NVIDIA cards.
- Redistributable firmware and `hardware.graphics` are on.

Which card does what:

| Card | How it is picked | Used by | Limit |
|---|---|---|---|
| **RTX 3050** (PCI `0000:02:00.0`) | Display card. KWin is pinned to it through `/run/display-gpu` (a symlink to `/dev/dri/by-path/pci-0000:02:00.0-card`) | Plasma desktop and both monitors; [`nemotron-speech`](nemotron-speech.md) (live speech-to-text, 127.0.0.1:8089; **off since Dec 19, 2026**, so the card has its roughly 3 GB back) | gpu-vram-guard: cap 3,072 MiB; needs about 4 GiB free to start (cap + 1,024 MiB); stops if free VRAM on the card drops under 512 MiB |
| **GTX 1660 SUPER** (UUID `GPU-f2ae9716-6783-f900-4fed-c05b9cb3a6aa`) | By UUID | [`jarvis-voice`](jarvis-voice.md) (Chatterbox Turbo TTS, 127.0.0.1:8092). `llama-cpp-spark` ([Spark](spark.md)) also uses it but is **off** since Dec 1 (it filled the card) | gpu-vram-guard: cap 5,000 MiB, reserve 256 MiB, floor 128 MiB |
| **Intel iGPU** (`/dev/dri/by-path/pci-0000:00:02.0-render`) | By PCI path | [Jellyfin](jellyfin.md) transcoding (its VA-API driver pinned to `iHD`, so NVIDIA's VA-API doesn't affect it); the AV1 trial's QuickSync check | none |
| Not chosen yet | `my.services.fluid-speech.gpu` / `gpuName` / `capMiB` | [`fluid-speech`](fluid-speech.md) (off until a card and cap are picked) | gpu-vram-guard |
| CPU only, no GPU | | Immich machine learning (`accelerationDevices` left empty), the message router (`CUDA_VISIBLE_DEVICES = ""`) | |
| Both NVIDIA cards visible | Device allow-list | the `nix-forge` GitHub runner, for one-off model tests ([GitHub runners](github-runners.md)) | none |

**gpu-vram-guard** (`packages/gpu-vram-guard.nix`) runs each GPU service on one card: it checks the card's name, refuses to start without enough free VRAM, sets `CUDA_VISIBLE_DEVICES` to that card only, and every 2 seconds kills the program if it goes over its cap or if free VRAM on the card falls under the floor. A refusal or kill exits with code 75; the unit then stays failed (no restart loop) and the deploy report lists it. The driver itself has no hard VRAM limit on GeForce cards, so the cap is enforced by watching.

## Hook it up
A new GPU service should do what the existing ones do: run under `gpu-vram-guard` with `--gpu` (PCI bus id or UUID from `nvidia-smi`), `--expect` (part of the card's name), `--cap`, `--reserve`, `--floor`, and allow the NVIDIA device nodes (`/dev/nvidiactl`, `/dev/nvidia0` or `1`, `/dev/nvidia-uvm`, `/dev/nvidia-uvm-tools`), because the default sandbox hides them. Copy the pattern from `modules/services/nemotron-speech/nemotron-speech.nix`. Keep heavy jobs off the RTX 3050; it drives the screens.

## Use it
1. **See both cards and their VRAM.** Why: the first look when anything GPU-related acts up.
```sh
nvidia-smi
```
Check: two cards listed (3050 and 1660 SUPER), each with memory used / total and the processes on it.
2. **Card names, UUIDs and order.** Why: the UUID and PCI id are what the modules use.
```sh
nvidia-smi -L
```
3. **Compact numbers per card.**
```sh
nvidia-smi --query-gpu=index,name,pci.bus_id,memory.used,memory.total,temperature.gpu,utilization.gpu --format=csv
```
4. **Which program uses how much VRAM.**
```sh
nvidia-smi --query-compute-apps=gpu_bus_id,pid,process_name,used_memory --format=csv
```
Check: when both are running, one entry each for the jarvis-voice program (a Python process) and the nemotron-speech server. The exact process names are not confirmed from the config. The first column is the card's PCI id; `00000000:02:00.0` is the RTX 3050.
5. **Driver version actually loaded.**
```sh
cat /proc/driver/nvidia/version
```
6. **Did the guard stop a service?** Why: a guard stop looks like a plain failure.
```sh
journalctl -u nemotron-speech.service -n 30 --no-pager
```
```sh
journalctl -u jarvis-voice.service -n 30 --no-pager
```
Look for the guard's lines about VRAM and exit code 75.

## Start, stop, restart
The driver has no service. A driver change takes effect after a reboot (or at least logging out and back in, per `lessons.md`). Restart a GPU service instead (asks for your password):
```sh
sudo systemctl restart jarvis-voice.service
```
```sh
pkexec systemctl restart nemotron-speech.service
```
A unit stopped by the guard stays failed until you start it again.

## Health and logs
```sh
nvidia-smi
```
```sh
lsmod | grep '^nvidia'
```
```sh
ls -l /run/display-gpu
```
```sh
journalctl -k -b --no-pager | grep -i nvrm | tail -n 20
```
`NVRM` lines are the driver's own kernel messages; `Xid` errors there mean the card or driver hit a fault.

## Turn it on or off for good
Not practical: Plasma, `nemotron-speech` and `jarvis-voice` all refuse to build without `hardware/nvidia`. Turning it off means turning those off first. Through GitOps ([GitOps and deploys](gitops-and-deploys.md)).

## Change its settings
In `modules/hardware/nvidia.nix`, commit, push `staging`, reboot after the deploy:
- **Driver branch:** `package = config.boot.kernelPackages.nvidiaPackages.stable;` (nixpkgs also offers other branches such as `beta`; not used here).
- **Video decode on NVIDIA:** `videoAcceleration` (`true`/`false`).
- **Suspend support:** `powerManagement.enable`.
- **A service's card or cap:** in that service's module (`capMiB`, `gpu` lines), not here.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| `nvidia-smi` says it can't talk to the driver | Kernel and driver out of step after an update, before reboot | `cat /proc/driver/nvidia/version` | Reboot |
| `nemotron-speech` failed, exit 75 | Guard: not enough free VRAM on the 3050 (needs about 4 GiB free to start) or over 3,072 MiB | `journalctl -u nemotron-speech.service -n 30 --no-pager` | Close GPU-heavy apps/browser tabs, then `pkexec systemctl start nemotron-speech.service` |
| `jarvis-voice` failed, exit 75 | Over 5,000 MiB or the 1660 ran short | `nvidia-smi` | Find what else is on the 1660 (Spark should be off), start it again |
| Black screen at login | KWin not on the 3050 | `ls -l /run/display-gpu` | The symlink must point at `pci-0000:02:00.0-card` (`modules/desktop/plasma.nix`) |
| Choppy video in Chrome | Decode and compositor are separate issues (`lessons.md`) | `nvidia-smi` | Log out and back in after a driver change; check monitor refresh rates |
| Desktop stutters with a GPU service running | Display card short on VRAM | `nvidia-smi --query-gpu=index,name,memory.used,memory.total --format=csv` | Keep the 3050's free VRAM up; guard floor is 512 MiB |

## Remove it
Not removable while the desktop and GPU services need it. If ever removed, nothing is stored by the driver, so nothing is left behind.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
