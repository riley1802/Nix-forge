# App controls (start, stop and restart apps without a password)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/system/app-controls.nix` · **Last checked:** 2026-12-24

The Start, Restart and Stop buttons on the app cards in your desktop app on Minty reach this desktop over SSH as `rileyt`. Without this module the desktop asks for an admin password, and the buttons can't answer it. This module removes that question for 21 apps and nothing else. **It does not give root.**

## At a glance
| | |
|---|---|
| Unit | none; it is one rule for polkit (the part of Linux that decides who may do what) |
| Config | `modules/system/app-controls.nix`, turned on in `hosts/nixos/default.nix` |
| Secrets | none |

## What is allowed without a password
`start`, `stop` and `restart`, for the user `rileyt` only, on these services:

| App | Service |
|---|---|
| Jellyfin, Seerr, Sonarr, Radarr, Lidarr, Bazarr, Prowlarr, qBittorrent, Cleanuparr | `jellyfin`, `seerr`, `sonarr`, `radarr`, `lidarr`, `bazarr`, `prowlarr`, `qbittorrent`, `cleanuparr` |
| Immich | `immich-server`, `immich-machine-learning`, `redis-immich` |
| FreshRSS | `phpfpm-freshrss`, `nginx` |
| Vaultwarden, n8n, ntfy | `vaultwarden`, `n8n`, `ntfy-sh` |
| SearXNG, Crawl4AI | `searx`, `podman-crawl4ai` |
| Rust server | `rust-server` |
| Homepage | `homepage-dashboard` |
| What's running | `whats-running`, `whats-running-collect`, `whats-running-alert` |
| Desktop metrics, Desktop journal | `prometheus-node-exporter`, `systemd-journal-gatewayd` |

T3 Code and RustDesk are not listed: they run under your own login and never needed a password.

Everything else still asks: every other service, `enable`, `disable`, editing services, `daemon-reload` and shutting down.

**The trade-off:** any program running as `rileyt` on this desktop, or signed in as `rileyt` over SSH, can stop these apps too, Vaultwarden and the phone alerts included.

## Use it by hand
Plain `systemctl`, **without** `pkexec` (that is a different check and still asks):
```sh
systemctl restart sonarr.service
```

## Good to know
- A stopped app comes back after a restart of the desktop, and may come back when a new version of this config deploys.
- The Rust server is the exception: it runs only while Rust is open on Minty. Start gives it 2 minutes, unless Rust is open there ([guide](rust-server.md#when-it-runs)).
- The Desktop journal starts itself again the next time something opens its page, because its socket stays on.
- Stopping `whats-running-alert` or `ntfy-sh` also stops the phone alerts.

## Change it
Edit `units` in the module, through a pull request. Each name added is something that can then be stopped without a password.

## Check it
Restart one app you can spare for a moment, over SSH or in a terminal here. It should finish without asking for a password:
```sh
systemctl --no-ask-password restart sonarr.service && echo allowed
```

## Remove it
Set `my.system.app-controls.enable = false;` in `hosts/nixos/default.nix` and deploy. The buttons then say the desktop doesn't allow it. Nothing is left behind.

## Tested
The rule's logic was run in Node on Minty with a stand-in for polkit. The real polkit on the desktop has not run it yet.
