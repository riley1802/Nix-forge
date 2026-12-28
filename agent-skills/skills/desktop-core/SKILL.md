---
name: "desktop-core"
description: "Use when a task touches the base of Riley's NixOS desktop rather than one app: disks and mounts (/vault, /data, /mnt/game-drive), PostgreSQL, Podman, Tailscale Serve, firewall, DNS, NVIDIA GPUs, Vaultwarden, FreshRSS, backups, GitHub runners and release signing, Homepage, Claude Remote Control, RustDesk or the Rust game server."
---

# The desktop's base

`nixos`, NixOS 26.11, KDE Plasma 6 on Wayland, user `rileyt`. Everything here is set in Nix-forge; change it only by PR (skill `nix-forge-changes`). `nixctl status` on the desktop is the first look when something seems wrong.

## Pieces

| Piece | Units / where | Health | Notes |
| --- | --- | --- | --- |
| Disks | `/vault` (SSD), `/data` (NVMe), `/mnt/game-drive` (4 TB USB, NTFS) | `findmnt /mnt/game-drive`; unit `mnt-game\x2ddrive.mount` | Media view on top: skill `media-stack` |
| PostgreSQL (one server) | `postgresql` | `systemctl status postgresql --no-pager` | DBs for Immich, FreshRSS. Peer auth: no passwords. Don't add a second database server |
| Podman | `podman.socket`, `podman-NAME` per container | none (`podman --remote --url unix:///run/podman/podman.sock ps`) | Containers publish `127.0.0.1:HOST:CONTAINER` only; native NixOS modules before containers |
| Tailscale | `tailscaled`, `tailscale-serve`, `tailscale-funnel` | `tailscale status`; `tailscale serve status` | One Serve unit holds every HTTPS route. Funnel is off: nothing on the desktop is public |
| Firewall | `firewall` | `systemctl status firewall` | Service ports open on `tailscale0` only |
| DNS (this desktop) | `dnsproxy` on 127.0.0.1 | `systemctl status dnsproxy` | Asks AdGuard Home, then Cloudflare over TLS if that is down; `*.ts.net` via MagicDNS (100.100.100.100) |
| DNS and ad blocking (home, tailnet) | `adguardhome` | `dig +short @192.168.50.101 doubleclick.net` gives `0.0.0.0` | Page `https://nixos.taile9f484.ts.net:3053`. Stopping it can stop DNS for the house and the phone |
| Network | `NetworkManager` | `nmcli general` | |
| GPUs | kernel driver | `nvidia-smi` | RTX 3050 (screen) and GTX 1660 SUPER (voice, document OCR), 6 GB each; the 1660 is nearly full |
| Vaultwarden | `vaultwarden` | `https://nixos.taile9f484.ts.net:8222` | Passwords: never read or print its data |
| FreshRSS | `phpfpm-freshrss`, `nginx` | `https://nixos.taile9f484.ts.net:8095` | |
| Homepage | `homepage-dashboard` | `https://nixos.taile9f484.ts.net:3010` | Rule: every tailnet service has a card; keep it current in the same PR |
| GitHub runners | `github-runner-nix-forge`, `github-runner-ledger-rush` | `systemctl status <unit> --no-pager` | The second signs the game's releases; its keystore is an agenix secret. Agents never sign |
| Backup | none | | No off-site backup of anything. Vaultwarden, Immich and the databases exist on this desktop only (n8n workflows and Vaultwarden also have a nightly copy on the same machine) |
| Claude Remote Control | `claude-remote-control` (user unit) | `systemctl --user status claude-remote-control` | How Riley's Claude chats work on this machine |
| RustDesk | autostart at login | `pgrep -af rustdesk` | Remote screen from the phone, tailnet only |
| Rust game server | `rust-server` | `journalctl -u rust-server -n 50 --no-pager` | Carbon, 10000x, tailnet only, `100.84.132.3:28015`. RCON password file: never print it |

## Doing things

- Restart: `pkexec systemctl restart UNIT`. It asks Riley's password, so with no one there (overnight, from Minty) put the command in your report instead of running it.
- Logs: `journalctl -u UNIT -n 50 --no-pager`; user units with `--user`.
- A "temporary" hand fix (editing `/etc`, `systemctl edit`, `nixctl apply`) is undone by the next deploy. Fix it in a PR.
- Secrets live in `secrets/*.age` (agenix). Riley adds and changes them; you name what's needed.

## Gotchas

- Guides still say `sudo` in places; use `pkexec`. On NixOS `pkexec` drops PATH: `pkexec env "PATH=$PATH" <cmd>`.
- The game drive mounts late at boot; `media-stack-boot.timer` retries. A missing `/mnt/game-drive` is the first thing to check when media breaks.
- Anything on a GPU must leave room for the screen (the RTX 3050).

Details: `~/Nix-forge/docs/master-user-guide.md` (Desktop section), `docs/guides/<piece>.md`.
