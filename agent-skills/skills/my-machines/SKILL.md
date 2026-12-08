---
name: "my-machines"
description: "Use when a task touches Riley's machines: which computer you are on, how to reach the desktop, Minty, the Pi or the Fold, tailnet names and IPs, users, SSH keys, ports, HTTPS on *.ts.net, or whether something runs on the desktop or on Minty."
---

# Riley's machines

First find out where you are: `hostname` prints `rileys-minty` (Minty) or `nixos` (the desktop).

## The four devices

| Device | Hostname | User | Tailnet | How it is managed |
| --- | --- | --- | --- | --- |
| Desktop (NixOS 26.05, KDE Plasma 6) | `nixos` | `rileyt` | 100.84.132.3, `nixos.taile9f484.ts.net` | Only through Nix-forge pull requests (skill `nix-forge-changes`). Never by hand. |
| Minty (Linux Mint laptop, his daily driver) | `rileys-minty` | `riley` | 100.117.150.108, `rileys-minty.taile9f484.ts.net` | Installed by hand. Hand-made files live in `~/Nix-forge/minty/`. |
| Raspberry Pi (Pi-hole DNS) | `raspberrypi` | `rileyt` | 100.96.188.54 (LAN 192.168.50.112) | By hand. Not in the repo. Leave it alone unless asked. |
| Phone, Galaxy Z Fold7 | `rileys-z-fold7` | | tailnet | His. App installs on it are his to do. |

Hardware: the desktop has two 6 GB GPUs (RTX 3050 drives the screen, GTX 1660 SUPER), Core Ultra 7 265K. Minty has an RTX 3070 Ti Laptop (8 GB), Ryzen 9 6900HX, 30 GB RAM. The local models run on Minty (skill `local-models`).

## Reaching one machine from another

- Desktop from Minty: `ssh rileyt@nixos` (tailnet).
- Minty from the desktop: `ssh laptop` (alias for `riley@rileys-minty`).
- Everything is on the tailnet `taile9f484.ts.net`. Nothing is opened to the internet except the Cassini passkey file on Funnel.
- Web pages: Chrome forces HTTPS on `*.ts.net`, so plain `http://name.ts.net:PORT` fails. Use `https://nixos.taile9f484.ts.net:PORT` (Tailscale Serve gives the certificate) or the tailnet IP.

## Keys on Minty (never print or copy a key)

| File | What it is |
| --- | --- |
| `~/.ssh/github_minty` | Riley's GitHub account key: push and pull every repo |
| `~/.ssh/nixforge_deploy` | Read-only deploy key for Nix-forge only |
| `~/.ssh/overnight-phone` | Phone-tools key: only runs the desktop's phone gate (skill `android-tooling`) |
| `~/.config/polystrata/api-key` | PolyStrata key (mode 600) |

`gh` on Minty is signed in as `riley1802`. Minty's git name and email are not set yet; don't set them yourself.

## Rules that hold on every machine

- Root: `pkexec`, never `sudo`. On NixOS `pkexec` drops PATH, so use `pkexec env "PATH=$PATH" <command>`. Guides that still say `sudo` are old wording; use `pkexec`.
- `pkexec` asks Riley for his password. If no one is there to type it (overnight, headless), don't run it: write the command into your report.
- Secrets: never print, log, commit or paste them. Riley adds secrets himself; give him the command first, then he copies, then he pastes.
- Installing anything or changing settings on Minty, the Pi or the Fold needs his yes first.
- A desktop service that is not reachable on the tailnet is a bug, but report it; don't open firewall ports by hand.

## Where to look next

| Question | Skill |
| --- | --- |
| Which model, how to call PolyStrata | `local-models` |
| Change anything on the desktop | `nix-forge-changes` |
| Emulator, Fold, adb, Maestro | `android-tooling` |
| A desktop service's port or health check | `desktop-ai-services`, `media-stack`, `monitoring-alerts`, `desktop-core` |
| Every skill and what it covers | `my-setup` |

Full details: `~/Nix-forge/docs/master-user-guide.md` (one short section per service, each linking to its guide in `docs/guides/`).
