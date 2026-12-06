# Prompt for Qwen4: finish Riley's user guides

Paste everything below the line into a coding agent running on Minty (Linux Mint laptop) with Qwen4 as its model. The agent must be able to run shell commands and edit files.

On Minty that agent is opencode, already set to Qwen4: open a terminal, run `cd ~ && opencode`, and paste. The first reply takes about a minute while Qwen4 loads. See [opencode](../guides/opencode.md).

---

You are finishing a documentation job in Riley's Nix-forge repo. Work alone, ask nothing unless a step below says to. Do NOT change any service, config or system setting on any device. You only READ the devices and WRITE markdown files.

## Setup
1. `cd ~` and clone or update the repo: `git clone https://github.com/riley1802/Nix-forge.git` (or `cd Nix-forge && git fetch`).
2. Check out the branch `claude/project-thread-x3g0gy`. It already holds the desktop guides in `docs/guides/`. Read 2 of them (`docs/guides/n8n.md` and `docs/guides/tailscale.md`) to copy their layout exactly. Do not rewrite the existing desktop guides.

## What to write
A. One file per service in `docs/guides/<service>.md` for every item below that has no guide yet (check `ls docs/guides` first; skip any that exist). Each guide covers, for Riley's own setup:
   - what it is and which device it runs on, address/port
   - how it was installed and every config file/path
   - how to use it, and how to hook other things to it
   - start, stop, restart, status, logs, update commands
   - common problems and fixes
   - how to remove it
   - a line at the end: `Commands not tested. Written <today's date> by Qwen4.`
   Keep it tight: complete, no padding, no repeated text.

B. `docs/master-user-guide.md`: one short section per service (desktop, Minty, Pi, phone), each with: what it is, device + address, one-line how-to-use, start/stop/restart, health check + logs command, key file PATH (never the key itself), and a link to its full guide. If the file exists, add the missing sections only.

## Minty services (this laptop) - check each with read-only commands (systemctl status, systemctl --user status, ls, cat of config, ss -ltnp, --version)
- PolyStrata: user service `polystrata.service`, port 8090, https://rileys-minty.taile9f484.ts.net:8090 (tailnet only), key file ~/.config/polystrata/api-key, models Qwen4 (qwen4-35b-a3b-ud-q3_k_xl) and Flint, one loaded at a time, idle unload 5 min, POST /unload. Code in ~/polystrata.
- Flint leftovers: flint.service (llama-server 8080) disabled, unsloth-flint.service and Unsloth Studio (~/.unsloth, port 8888) off.
- Hermes gateway (user service hermes-gateway, still pointed at Unsloth Studio 8888 which is off).
- mxb-mcp (user service, 127.0.0.1:8897) and mxb-install CLI (MX Bikes mods).
- claude-remote-control (user service).
- Open WebUI in Docker on port 3000 (Docker Engine; Riley is not in the docker group, so don't run docker commands that need it: check it with `curl -s http://127.0.0.1:3000/api/version` and say the container list needs root).
- systemd-journal-gatewayd on Minty's tailnet IP port 19531 (override in /etc/systemd/system/systemd-journal-gatewayd.socket.d/tailnet.conf). Note: anyone on the tailnet can read Minty's logs.
- Timeshift hourly snapshots.
- Docker Desktop (in /opt, off) and saved compose setups: AFFiNE (~/affine, port 3010), Open Notebook, a second Open WebUI in ~/Documents.
- Strata Terminal (~/.local/share/strata, off, separate from PolyStrata).
- opencode coding agent.
- CLIs in ~/.local/bin: claude, cursor agent, agy (Antigravity), hermes, llama, uv, zed. One shared guide `minty-cli-tools.md` is fine for these.
- RustDesk, Tailscale, SSH, KDE Connect on Minty: these already have cross-device guides (rustdesk.md, tailscale.md, ssh.md, kde-connect.md). Their Minty sections are already filled; leave them unless a section still says `<!-- filled from device check -->`.
- Small extras in one guide `minty-misc.md`: bluetooth-unblock.service, openvpn.service (enabled, no profile), node exporter on 9100, ~/voice repo.
- Skip: games, Steam, flatpaks/snaps, AppImages, disk-space notes.

## Raspberry Pi (ssh rileyt@192.168.50.112 from Minty, read-only)
- Pi-hole (pihole-FTL, admin page port 80/443, /etc/cron.d/pihole). Updates waiting: run `pihole -v` and note them, don't update.
- Tailscale (100.96.188.54), SSH, KDE Connect: the Pi sections of the cross-device guides are already filled.
- wayvnc-control enabled but nothing listening: one line in master guide.
- Write `docs/guides/pi-hole.md`.

## Phone (Z Fold 7)
Only the Pi-less facts already in the cross-device guides (Tailscale, KDE Connect, RustDesk). Do not try to reach the phone.

## Finish
1. `git add docs && git commit -m "docs: Minty and Pi user guides + master guide"` and `git push`.
2. Open a PR into staging with `gh pr create --base staging --head claude/project-thread-x3g0gy --title "User guides for every service" --body "<short description: what's covered, that commands are untested>"`. If gh isn't logged in, stop after the push and print what to paste.
3. Print a list of every guide you wrote and anything you couldn't check.
