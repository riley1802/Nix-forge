# NVIDIA driver and GPUs

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/system/nvidia.nix` · **Last checked:** 2026-12-06

The desktop has two NVIDIA cards (6 GB each) plus Intel's built-in graphics. This module installs NVIDIA's proprietary driver. This guide also says what uses which card and how to see what is using VRAM.

## At a glance
| | |
|---|---|
| Address | none (hardware driver) |
| Local port | none |
| Unit | none of its own (kernel driver, loaded at boot because the desktop's X server setting uses `nvidia`) |
| Config | `modules/system/nvidia.nix`; per-card choices in the service modules listed below |
| Data | none |
| Secrets | none |

## How it's set up
Source files: `modules/system/nvidia.nix`, `modules/desktop/plasma.nix`, `modules/apps/immich.nix`, `modules/media/jellyfin.nix`, `modules/dev/github-runner.nix`, `README.md`, `docs/agents/nix-agent.md`.

Driver settings (`modules/system/nvidia.nix`):
- On/off line: `my.system.nvidia.enable = true;`.
- Package: driver **595.71.05**, held there on purpose since the move to NixOS 26.11 (Dec 27, 2026). 26.11 ships 620.73.04, and people report KDE on Wayland freezing at login with it when two or more monitors are connected, on RTX 30 cards too ([NVIDIA forum](https://forums.developer.nvidia.com/t/620-release-feedback-discussion/388030?page=3)). It was not tried on this desktop. While it is held, NVIDIA's own security fixes don't arrive; go back to `nvidiaPackages.stable` once a fixed driver is in nixos-26.11.
- `open = false` (NVIDIA's closed kernel module). `modesetting.enable = true`.
- `powerManagement.enable = false` on purpose (Dec 4): it only saves GPU memory across suspend and hibernate, and nothing here sets up sleep.
- `videoAcceleration = true` (Dec 4): adds the VA-API driver so browsers and players can decode video on the NVIDIA cards.
- Redistributable firmware and `hardware.graphics` are on.

Which card does what:

| Card | How it is picked | Used by | Limit |
|---|---|---|---|
| **RTX 3050** (PCI `0000:02:00.0`) | Display card. KWin is pinned to it through `/run/display-gpu` (a symlink to `/dev/dri/by-path/pci-0000:02:00.0-card`) | Plasma desktop and both monitors. No service runs on it | none |
| **GTX 1660 SUPER** (UUID `GPU-f2ae9716-6783-f900-4fed-c05b9cb3a6aa`) | By UUID | Nothing. It ran Cassini's voice and document OCR until Dec 2026 | none |
| **Intel iGPU** (`/dev/dri/by-path/pci-0000:00:02.0-render`) | By PCI path | [Jellyfin](jellyfin.md) transcoding (its VA-API driver pinned to `iHD`, so NVIDIA's VA-API doesn't affect it) | none |
| CPU only, no GPU | | Immich machine learning (`accelerationDevices` left empty) | |
| Both NVIDIA cards visible | Device allow-list | the `nix-forge` GitHub runner, for one-off model tests ([GitHub runners](github-runners.md)) | none |

## Hook it up
No service runs on a card now. A new one has to name its card (the UUID from `nvidia-smi -L`) and allow the NVIDIA device nodes (`/dev/nvidiactl`, `/dev/nvidia0` or `1`, `/dev/nvidia-uvm`, `/dev/nvidia-uvm-tools`), because the default sandbox hides them. Keep heavy jobs off the RTX 3050; it drives the screens. The driver has no hard VRAM limit on GeForce cards: Cassini's services ran under a small watcher that enforced one, `packages/gpu-vram-guard.nix` at commit `319dca9`, worth taking back for the next GPU service.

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
Check: the first column is the card's PCI id; `00000000:02:00.0` is the RTX 3050.
5. **Driver version actually loaded.**
```sh
cat /proc/driver/nvidia/version
```

## Start, stop, restart
The driver has no service. A driver change takes effect after a reboot (or at least logging out and back in, per `docs/agents/lessons.md`).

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
Not practical: Plasma refuses to build without `system/nvidia`. Turning it off means turning that off first. Through GitOps ([GitOps and deploys](gitops-and-deploys.md)).

## Change its settings
In `modules/system/nvidia.nix`, commit, push `staging`, reboot after the deploy:
- **Driver branch:** `package = config.boot.kernelPackages.nvidiaPackages.stable;` (nixpkgs also offers other branches such as `beta`; not used here).
- **Video decode on NVIDIA:** `videoAcceleration` (`true`/`false`).
- **Suspend support:** `powerManagement.enable`.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| `nvidia-smi` says it can't talk to the driver | Kernel and driver out of step after an update, before reboot | `cat /proc/driver/nvidia/version` | Reboot |
| Black screen at login | KWin not on the 3050 | `ls -l /run/display-gpu` | The symlink must point at `pci-0000:02:00.0-card` (`modules/desktop/plasma.nix`) |
| Choppy video in Chrome | Decode and compositor are separate issues (`docs/agents/lessons.md`) | `nvidia-smi` | Log out and back in after a driver change; check monitor refresh rates |
| Desktop stutters with a GPU service running | Display card short on VRAM | `nvidia-smi --query-gpu=index,name,memory.used,memory.total --format=csv` | Keep the 3050's free VRAM up; no service should be on it |

## Remove it
Not removable while the desktop needs it. If ever removed, nothing is stored by the driver, so nothing is left behind.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
