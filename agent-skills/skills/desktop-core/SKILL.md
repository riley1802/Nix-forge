---
name: "desktop-core"
description: "Use when a task touches the base of Riley's NixOS desktop rather than one app: disks and mounts (/vault, /data, /mnt/game-drive), PostgreSQL, Podman and Portainer, Tailscale Serve, firewall, DNS, NVIDIA GPUs, Vaultwarden, FreshRSS, backups, GitHub runners and release signing, Homepage, Claude Remote Control, RustDesk, Steam or the Rust game server."
---

# The desktop's base

`nixos`, NixOS 26.05, KDE Plasma 6 on Wayland, user `rileyt`. Everything here is set in Nix-forge; change it only by PR (skill `nix-forge-changes`). `nixctl status` on the desktop is the first look when something seems wrong.

## Pieces

| Piece | Units / where | Health | Notes |
| --- | --- | --- | --- |
| Disks | `/vault` (SSD), `/data` (NVMe), `/mnt/game-drive` (4 TB USB, NTFS) | `findmnt /mnt/game-drive`; unit `mnt-game\x2ddrive.mount` | Media view on top: skill `media-stack` |
| PostgreSQL (one server) | `postgresql` | `systemctl status postgresql --no-pager` | DBs for Immich, FreshRSS, Cassini hub. Peer auth: no passwords. Don't add a second database server |
| Podman + Portainer | `podman.socket`, `podman-portainer` | Portainer `https://nixos.taile9f484.ts.net:9443` | Containers publish `127.0.0.1:HOST:CONTAINER` only; native NixOS modules before containers |
| Tailscale | `tailscaled`, `tailscale-serve`, `tailscale-funnel` | `tailscale status`; `tailscale serve status` | One Serve unit holds every HTTPS route. Funnel only for Cassini's passkey file |
| Firewall | `firewall` | `systemctl status firewall` | Service ports open on `tailscale0` only |
| DNS | `dnsproxy` | `systemctl status dnsproxy` | DNS over TLS to Cloudflare; `*.ts.net` via MagicDNS (100.100.100.100) |
| Network | `NetworkManager` | `nmcli general` | |
| GPUs | kernel driver | `nvidia-smi` | RTX 3050 (screen + speech) and GTX 1660 SUPER (voice), 6 GB each; both nearly full |
| Vaultwarden | `vaultwarden` | `https://nixos.taile9f484.ts.net:8222` | Passwords: never read or print its data |
| FreshRSS | `phpfpm-freshrss`, `nginx` | `https://nixos.taile9f484.ts.net:8095` | |
| Homepage | `homepage-dashboard` | `https://nixos.taile9f484.ts.net:3010` | Rule: every tailnet service has a card; keep it current in the same PR |
| GitHub runners | `github-runner-nix-forge`, `github-runner-cassini`, `github-runner-ledger-rush` | `systemctl status <unit> --no-pager` | The last two sign app releases; keystores are agenix secrets. Agents never sign |
| Backup | `restic-backups-desktop.timer` | | **Off** right now (`my.infra.backup.enable = false`; its Drive secret is missing); ntfy `backup` on failure once on |
| Claude Remote Control | `claude-remote-control` (user unit) | `systemctl --user status claude-remote-control` | How Riley's Claude chats work on this machine |
| RustDesk | autostart at login | `pgrep -af rustdesk` | Remote screen from the phone, tailnet only |
| Rust game server | `rust-server` | `journalctl -u rust-server -n 50 --no-pager` | Carbon, 10000x, tailnet only, `100.84.132.3:28015`. RCON password file: never print it |
| Steam | `steam` | `command -v steam` | |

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
