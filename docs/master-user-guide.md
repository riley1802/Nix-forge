# Master user guide

One short section for everything running on Riley's devices: what it is, where it lives, how to restart it, how to check it, and where its key file is. Each section links to a full guide in [guides/](guides/) with setup, use, settings, troubleshooting and removal for this exact setup.

**Rule:** anything added to any device gets a section here and a full guide, written with the change.

**Homepage rule:** anything on any device that is reachable on Tailscale also gets a card on [Homepage](guides/homepage.md), in the same change.

**Commands:** written from the config and the devices on Dec 6, 2026. Desktop commands haven't been test-run. Minty and Pi commands marked as run in each guide's Tested section ran read-only. Read-only checks (status, logs, health) are safe to try first.

## Devices
| Device | Name | Addresses | User |
|---|---|---|---|
| Desktop (NixOS) | `nixos` | tailnet 100.84.132.3, `nixos.taile9f484.ts.net` | `rileyt` |
| Minty (Linux Mint laptop) | `rileys-minty` | tailnet 100.117.150.108, `rileys-minty.taile9f484.ts.net` | `riley` |
| Raspberry Pi | `raspberrypi` | LAN 192.168.50.112, tailnet 100.96.188.54 | `rileyt` |
| Phone (Galaxy Z Fold7) | `rileys-z-fold7` | tailnet | |

Desktop services change through Nix-forge (see [GitOps and deploys](guides/gitops-and-deploys.md) and [nixctl](guides/nixctl.md)). Minty and Pi services were installed by hand.

Plain-HTTP `*.ts.net` names fail in Chrome. Use `https://` where a guide shows it, or the tailnet IP.

## Across devices

### Claude Code Remote Control
An always-on `claude remote-control` server on the desktop, so Riley's Claude chats can open Claude Code sessions here at any time to read, edit, run and debug things.

- **Where:** NixOS desktop (`nixos`), Minty
- **Unit:** `claude-remote-control.service` (a user unit: use `systemctl --user`)
- **Restart:** `systemctl --user restart claude-remote-control`
- **Health:** `systemctl --user status claude-remote-control`
- **Key file:** `~/.claude/.credentials.json` (the Claude sign-in, made by `claude` itself; never in the repo)
- **Full guide:** [guides/claude-remote-control.md](guides/claude-remote-control.md)

### KDE Connect
KDE Connect links the phone and the desktop: notifications, texts (SMS), clipboard sharing, file sending and media controls.

- **Where:** NixOS desktop (`nixos`), Minty, Raspberry Pi, Phone (Z Fold 7)
- **Unit:** none set by this repo (the daemon `kdeconnectd` starts with the desktop session)
- **Restart:** `kquitapp6 kdeconnectd` then `kdeconnectd &` (desktop), log out and back in (Minty)
- **Health:** `kdeconnect-cli -l`
- **Key file:** none in the repo (pairing keys are made by KDE Connect)
- **Full guide:** [guides/kde-connect.md](guides/kde-connect.md)

### RustDesk
RustDesk is remote desktop: from the phone (Android RustDesk app) you see and control the desktop's screen.

- **Where:** NixOS desktop (`nixos`), Minty; `100.84.132.3` (desktop's tailnet IP), direct-access port 21118 (tailnet only)
- **Unit:** `rustdesk-direct-access-seed.service` (one-time settings); the host itself starts from `/etc/xdg/autostart/rustdesk.desktop` at Plasma login
- **Restart:** quit and reopen RustDesk (desktop), `sudo systemctl restart rustdesk` (Minty)
- **Health:** `pgrep -af rustdesk` (desktop), `systemctl status rustdesk --no-pager` (Minty)
- **Key file:** none in the repo (the RustDesk password is set in the app and not confirmed from the config)
- **Full guide:** [guides/rustdesk.md](guides/rustdesk.md)

### SSH
SSH gives a terminal on one machine from another.

- **Where:** NixOS desktop (`nixos`), Minty, Raspberry Pi; `ssh rileyt@nixos` or `ssh rileyt@nixos.taile9f484.ts.net` (tailnet only)
- **Unit:** `sshd.service`
- **Restart:** `sudo systemctl restart sshd` (desktop), `sudo systemctl restart ssh` (Minty, Pi)
- **Health:** `systemctl status sshd` (desktop), `systemctl status ssh` (Minty, Pi)
- **Key file:** private keys under `/home/rileyt/.ssh/` (never in the repo)
- **Full guide:** [guides/ssh.md](guides/ssh.md)

### Tailscale
Tailscale is the private network (the "tailnet", `taile9f484.ts.net`) that joins Riley's devices wherever they are.

- **Where:** NixOS desktop (`nixos`), Minty, Raspberry Pi, Phone (Z Fold 7); `nixos.taile9f484.ts.net` (tailnet IP 100.84.132.3); service pages at `https://nixos.taile9f484.ts.net:PORT` (tailnet only)
- **Unit:** `tailscaled.service`, `tailscale-serve.service`, `tailscale-funnel.service`
- **Restart:** `sudo systemctl restart tailscaled`
- **Health:** `tailscale status`
- **Key file:** none in the repo (manual login, no auth key)
- **Full guide:** [guides/tailscale.md](guides/tailscale.md)


## Desktop

### Android app testing
A full Android testing kit on the desktop: one Android SDK, a test emulator (`cassini-test`), Android Studio, Maestro, mobile-mcp and scrcpy, for Claude Code, Cursor, agy and Qwen Code.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** none (commands you run: `android-emu`, `android-agents-setup`)
- **Restart:** `android-emu start`
- **Health:** `android-emu status`
- **From Minty:** daytime agents there use these tools with its phone-tools key (`~/.ssh/overnight-phone`), which can only start the phone tools: `phone-tools devices`, `phone-tools emu start|stop`
- **Key file:** none (the phone-tools key's public half is in `hosts/nixos/default.nix`)
- **Full guide:** [guides/android-testing.md](guides/android-testing.md)

### AV1 loop
Converts the movie library (h264 and VC-1) to AV1 on the CPU, one movie at a time, and replaces each original once the new file passes every check. **Originals are deleted for good**; a movie that fails a check stays as it was. Only starts a movie from 4 AM to 2 PM; the first run stops after 2 movies as a test.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `av1-loop.service` (the loop), `av1-loop.timer` (hourly)
- **Restart:** `pkexec systemctl start --no-block av1-loop.service`
- **Health:** `cat /var/lib/av1-loop/status.txt`, or Actions > av1-loop-report on GitHub
- **Key file:** none (failure alerts use `/run/agenix/ntfy-passwords`)
- **Full guide:** [guides/av1-loop.md](guides/av1-loop.md)

### AV1 trial
A one-time test Riley asked for on Dec 3 2026: it encodes one whole movie to AV1 on the CPU, measures time, size, quality and decode speed, and puts the copy next to the original in Jellyfin so both can be played back to back.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `av1-trial-1.service` (the encode, run id `1`); `av1-trial-qsv.service` + `av1-trial-qsv.timer` (QuickSync check)
- **Restart:** `sudo systemctl stop av1-trial-1.service`
- **Health:** `systemctl list-units --all --no-pager 'av1-trial-*'`
- **Key file:** none
- **Full guide:** [guides/av1-trial.md](guides/av1-trial.md)

### Backup
A nightly copy of the desktop's important data to Google Drive, made with restic (the backup program) through rclone (the Google Drive connector).

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `restic-backups-desktop.service` and `restic-backups-desktop.timer` (05:00 nightly), `backup-alert.service` (on failure)
- **Restart:** `sudo systemctl start --no-block restic-backups-desktop.service`
- **Health:** `systemctl list-timers restic-backups-desktop.timer --no-pager`
- **Key file:** `secrets/restic-password.age` (exists), `secrets/rclone-drive.age` (**missing**); `/run/agenix/ntfy-passwords` for the alert
- **Full guide:** [guides/backup.md](guides/backup.md)

### Bazarr
Bazarr finds and downloads subtitles for the shows in Sonarr and the movies in Radarr, and saves them next to the video files so Jellyfin shows them.

- **Where:** NixOS desktop (`nixos`); http://nixos.taile9f484.ts.net:6767 (tailnet only)
- **Unit:** `bazarr.service`
- **Restart:** `sudo systemctl restart bazarr.service`
- **Health:** `systemctl status bazarr.service --no-pager`
- **Key file:** none in the repo; subtitle-site logins and the Sonarr/Radarr API keys live in Bazarr's settings
- **Full guide:** [guides/bazarr.md](guides/bazarr.md)

### Cassini mail sync
Pulls IMAP into a local Maildir with mbsync, watches with goimapnotify, and re-syncs every 15 minutes if IDLE misses mail. **Off** until the three age secrets exist, Outlook is signed in by hand (oama), and `enable` is true. The Maildir is under `/data/mail`. Not on the tailnet; no Homepage card.

- **Where:** NixOS desktop (`nixos`); outbound IMAP only
- **Unit:** `cassini-mail-idle.service`, `cassini-mail-sync.service`, `cassini-mail-sync.timer`
- **Restart:** `pkexec systemctl restart cassini-mail-idle.service`
- **Health:** `systemctl is-active cassini-mail-idle.service`
- **Key file:** `secrets/cassini-mail-mbsyncrc.age`, `secrets/cassini-mail-imapnotify.age`, `secrets/cassini-mail-oama.age` (**missing**; account names and passwords stay in those files only, not in git)
- **Full guide:** [guides/cassini-mail.md](guides/cassini-mail.md)

### Cassini release and signing
Two modules that keep the Cassini app's signing key on this desktop and sign its releases here.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `cassini-signing-key-check.service` (key check), `github-runner-cassini.service` (the runner), `github-runner-cassini-token.path` (starts the runner when the token appears)
- **Restart:** `sudo systemctl restart github-runner-cassini.service`
- **Health:** `systemctl status cassini-signing-key-check.service --no-pager`
- **Key file:** `secrets/cassini-keystore.age` -> `/run/agenix/cassini-keystore`; `secrets/cassini-keystore-password.age` -> `/run/agenix/cassini-keystore-password`; runner token `/var/lib/github-runner-auth/cassini-token`
- **Full guide:** [guides/cassini-release-and-signing.md](guides/cassini-release-and-signing.md)

### Cleanuparr
Cleanuparr watches the download queues of Sonarr, Radarr, Lidarr and qBittorrent and removes downloads that are stalled, failed or blocked, so a replacement can be grabbed.

- **Where:** NixOS desktop (`nixos`); https://nixos.taile9f484.ts.net:11011 (tailnet only, through Tailscale Serve)
- **Unit:** `cleanuparr.service`
- **Restart:** `sudo systemctl restart cleanuparr.service`
- **Health:** `systemctl status cleanuparr.service --no-pager`
- **Key file:** none in the repo; its login and the API keys it stores are in `/var/lib/cleanuparr`
- **Full guide:** [guides/cleanuparr.md](guides/cleanuparr.md)

### Crawl4AI
Crawl4AI opens a web page in a headless browser and hands it back as clean Markdown, so agents can read pages. It's the reading half of the local research tools; [SearXNG](#searxng) is the search half.

- **Where:** NixOS desktop (`nixos`); https://nixos.taile9f484.ts.net:11235 (tailnet only, token needed on every call except `/health`); playground at `/playground`
- **Unit:** `podman-crawl4ai.service` (a Podman container)
- **Restart:** `pkexec systemctl restart podman-crawl4ai.service`
- **Health:** `curl -s http://127.0.0.1:11235/health`
- **Key file:** `/var/lib/crawl4ai/env` (root only, made on first start, not in git): the API token
- **Full guide:** [guides/crawl4ai.md](guides/crawl4ai.md)

### Disks and mounts
This module mounts the desktop's three extra disks: the vault SSD at `/vault`, the Samsung NVMe at `/data`, and the 4 TB USB game drive at `/mnt/game-drive`.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `vault.mount`, `data.mount`, `mnt-game\x2ddrive.mount`; media view `vault-media.service`, `media-directories.service`, retry timer `media-stack-boot.timer`
- **Restart:** `sudo systemctl start 'mnt-game\x2ddrive.mount'`
- **Health:** `systemctl status 'mnt-game\x2ddrive.mount' --no-pager`
- **Key file:** none
- **Full guide:** [guides/disks.md](guides/disks.md)

### DNS proxy (dnsproxy)
dnsproxy is the desktop's own DNS resolver: every program asks it to turn a name like `github.com` into an address, and it sends that question out encrypted (DNS over TLS to Cloudflare).

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `dnsproxy.service`
- **Restart:** `sudo systemctl restart dnsproxy`
- **Health:** `systemctl status dnsproxy`
- **Key file:** none
- **Full guide:** [guides/dnsproxy.md](guides/dnsproxy.md)

### Firewall
The NixOS firewall decides which network ports other devices may reach on the desktop.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `firewall.service`
- **Restart:** `sudo systemctl restart firewall`
- **Health:** `systemctl status firewall`
- **Key file:** none
- **Full guide:** [guides/firewall.md](guides/firewall.md)

### Fluent Bit
Fluent Bit reads the systemd journal (every service's log, Podman containers included) and sends each line to [Loki](guides/loki.md), so you can search logs in [Grafana](guides/grafana.md).

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `fluent-bit.service`
- **Restart:** `sudo systemctl restart fluent-bit.service`
- **Health:** `systemctl status fluent-bit.service --no-pager`
- **Key file:** none
- **Full guide:** [guides/fluent-bit.md](guides/fluent-bit.md)

### Fluid Speech Pro (speech-to-text for files)
**Status: OFF.** It is in the config but switched off until you pick its GPU and VRAM cap. Fluid Speech Pro is the more accurate speech-to-text model, meant for transcribing files on demand; [Nemotron Speech](guides/nemotron-speech.md) is the live one.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `fluid-speech.service` (does not exist while off)
- **Restart:** `sudo systemctl restart fluid-speech.service`
- **Health:** `systemctl is-active fluid-speech.service`
- **Key file:** none
- **Full guide:** [guides/fluid-speech.md](guides/fluid-speech.md)

### FreshRSS
FreshRSS is one feed reader for news, blogs, YouTube channels and subreddits, read in the browser or in a phone app that speaks the Google Reader API.

- **Where:** NixOS desktop (`nixos`); https://nixos.taile9f484.ts.net:8095 (tailnet only)
- **Unit:** `phpfpm-freshrss.service` (the app), `nginx.service` (the web server), `freshrss-updater.timer` (feed refresh), `freshrss-config.service` (setup at start), `freshrss-feeds.service` (one-time starter import)
- **Restart:** `sudo systemctl restart phpfpm-freshrss.service`
- **Health:** `systemctl status phpfpm-freshrss.service --no-pager`
- **Key file:** none in this repo. The API password is set by you in the web page
- **Full guide:** [guides/freshrss.md](guides/freshrss.md)

### GitHub runners
Three self-hosted GitHub Actions runners live on the desktop.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `github-runner-nix-forge.service`, `github-runner-cassini.service` (+ `github-runner-cassini-token.path`), `github-runner-ledger-rush.service` (+ `github-runner-ledger-rush-token.path`)
- **Restart:** `sudo systemctl restart github-runner-nix-forge.service`
- **Health:** `systemctl status github-runner-nix-forge.service --no-pager`
- **Key file:** `/var/lib/github-runner-auth/token`, `/var/lib/github-runner-auth/cassini-token`, `/var/lib/github-runner-auth/ledger-rush-token` (root-only, made by hand, not in git)
- **Full guide:** [guides/github-runners.md](guides/github-runners.md)

### GitOps and deploys
This is how a change to the config reaches the desktop: you push to the `staging` branch (or merge a pull request into `staging`), a check builds it on the desktop's own runner, a green check moves `main`, and Comin on the desktop switches to `main` within about a minute. Pull requests always go into `staging`; one aimed at `main` gets a red X.

- **Where:** NixOS desktop (`nixos`); https://github.com/riley1802/Nix-forge (Actions tab and commit statuses)
- **Unit:** `comin.service`, `deploy-report@<commit>.service`, `github-runner-nix-forge.service`
- **Restart:** `pkexec systemctl stop comin.service`
- **Health:** `systemctl status comin.service --no-pager`
- **Key file:** `secrets/github-deploy-status.age` (decrypted to `/run/agenix/github-deploy-status`, root-only); `/run/agenix/ntfy-passwords` for the failure push
- **Full guide:** [guides/gitops-and-deploys.md](guides/gitops-and-deploys.md)

### Gemini CLI
Google's terminal coding agent, signed in with your own Google account. It builds Cassini's job plans (`docs/build-plan/jobs` in the Cassini repo) here, where the repo, the hub tests and the Android build are.

- **Where:** NixOS desktop (`nixos`); the model runs in Google's cloud
- **Unit:** none (command you run: `gemini`)
- **Restart:** quit and run `gemini` again
- **Health:** `gemini --version`
- **Key file:** none in Git; your Google sign-in lives in `~/.gemini`
- **Full guide:** [guides/gemini-cli.md](guides/gemini-cli.md)

### Grafana
Grafana is the web page that draws graphs of the desktop's stats (from [Prometheus](guides/prometheus.md)) and lets you search its logs (from [Loki](guides/loki.md)).

- **Where:** NixOS desktop (`nixos`); https://nixos.taile9f484.ts.net:3000 (tailnet only)
- **Unit:** `grafana.service`
- **Restart:** `sudo systemctl restart grafana.service`
- **Health:** `systemctl status grafana.service --no-pager`
- **Key file:** `secrets/grafana-secret-key.age`, decrypted to the agenix path for `grafana-secret-key` (owner `grafana`, mode `0400`)
- **Full guide:** [guides/grafana.md](guides/grafana.md)

### homelab-ask-bot (Discord DM helper)
A small Discord bot that lets you DM questions to your homelab.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `homelab-ask-bot.service`
- **Restart:** `sudo systemctl restart homelab-ask-bot.service`
- **Health:** `systemctl status homelab-ask-bot.service --no-pager`
- **Key file:** `~/.config/homelab-ask-bot/discord-token`, `~/.config/homelab-ask-bot/allowed-user-id`, `~/.config/homelab-ask-bot/ask-key` (not in git, mode 600)
- **Full guide:** [guides/homelab-ask-bot.md](guides/homelab-ask-bot.md)

### Homepage
Homepage is your start page: every service on the tailnet in one place, with a status dot on each card (hover it for the response time), storage and CPU temperature on top, and live Jellyfin, Immich and qBittorrent numbers.

- **Where:** NixOS desktop (`nixos`); https://nixos.taile9f484.ts.net:3010 (tailnet only); Chrome on the desktop opens it at startup
- **Unit:** `homepage-dashboard.service`
- **Restart:** `pkexec systemctl restart homepage-dashboard`
- **Health:** `systemctl status homepage-dashboard --no-pager`
- **Keys:** `pkexec homepage-keys` saves the Immich and Jellyfin API keys (root-only file, not in git)
- **Full guide:** [guides/homepage.md](guides/homepage.md)

### Immich
Immich is the self-hosted photo and video backup and gallery.

- **Where:** NixOS desktop (`nixos`); https://nixos.taile9f484.ts.net:2283 (tailnet only)
- **Unit:** `immich-server.service`, plus `immich-machine-learning.service`, `redis-immich.service`, `immich-media-directory.service`, and the shared `postgresql.service`
- **Restart:** `sudo systemctl restart immich-server.service`
- **Health:** `systemctl status immich-server.service --no-pager`
- **Key file:** none in this repo
- **Full guide:** [guides/immich.md](guides/immich.md)

### Cassini hub (jarvis-hub)
The Cassini hub is the one service the Cassini app on your phone talks to.

- **Where:** NixOS desktop (`nixos`); `https://nixos.taile9f484.ts.net:8443` (tailnet only). The app's live connection is `wss://nixos.taile9f484.ts.net:8443/v1/ws`
- **Unit:** `jarvis-hub.service`, `cassini-assetlinks.service`; helpers `tailscale-serve.service`, `tailscale-funnel.service`
- **Restart:** `sudo systemctl restart jarvis-hub.service`
- **Health:** `systemctl status jarvis-hub.service --no-pager`
- **Key file:** `secrets/cassini-hub-polystrata.age`, the hub's own PolyStrata key. Models: Auto and Fast Qwen3.6, Smart Qwen4, Flint Flint (PolyStrata on Minty). Code: Cassini's `backend/hub`, pinned in the module
- **Full guide:** [guides/jarvis-hub.md](guides/jarvis-hub.md)

### Cassini cards
Hourly cards from your FreshRSS feeds, written by Qwen3.6, from 10 AM to midnight Central. They show in the Cassini app once the Cards tab is placed. A missing card is a skipped slot, not a made-up story.

- **Where:** Cassini hub on the NixOS desktop; FreshRSS at `127.0.0.1:8095`
- **Turn off:** leave `secrets/freshrss-api-password.age` unset, or stop the hub. Without that secret the hub reports FreshRSS isn't set up and writes no cards
- **When a card is missing:** `journalctl -u jarvis-hub -n 80 --no-pager` and look for `Cards slot` or `skipped:`
- **Full guide:** [guides/cassini-cards.md](guides/cassini-cards.md)

### Agent access (password-free service control)
Lets the user `rileyt` (and so agents working as him) start, stop, restart and reset-failed a fixed list of units with no password, and run read-only `psql -d jarvis` checks. No passwordless sudo or root; `pkexec` still asks, and every other unit and action still prompts.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `cassini-db-readonly.service` and `.timer` (the read-only database role)
- **Restart:** `systemctl restart cassini-db-readonly.service` (no password)
- **Health:** `systemctl status cassini-db-readonly.service --no-pager`
- **Key file:** none
- **Full guide:** [guides/agent-access.md](guides/agent-access.md)

### Cassini /data layout
`/data` (the Samsung NVMe) is Cassini's home for non-default data: `/data/knowledge` (the knowledge-base folder), `/data/postgres-index` (a Postgres tablespace for the search-index tables), `/data/cache`, and `/data/mail` (mail sync). Core records stay in the shared Postgres on `/`. The backup copies `/data` but skips mail, the index tablespace and cache.

- **Where:** NixOS desktop (`nixos`), `/data`
- **Unit:** `cassini-index-tablespace.service` (one-shot, creates the tablespace)
- **Restart:** `pkexec systemctl restart cassini-index-tablespace.service`
- **Health:** `systemctl status cassini-index-tablespace.service --no-pager`
- **Key file:** none
- **Full guide:** [guides/cassini-data.md](guides/cassini-data.md)

### Cassini knowledge models
Harrier embeddings and a Qwen3 re-ranker for Cassini's knowledge base, both on the CPU only.

- **Where:** NixOS desktop (`nixos`); https://nixos.taile9f484.ts.net:8086 (embeddings) and https://nixos.taile9f484.ts.net:8110 (re-ranker), tailnet only
- **Unit:** `cassini-harrier.service`, `cassini-reranker.service`
- **Restart:** `pkexec systemctl restart cassini-harrier.service` (or `cassini-reranker.service`)
- **Health:** `curl -s http://127.0.0.1:8086/health`, `curl -s http://127.0.0.1:8110/health`
- **Key file:** none
- **Full guide:** [guides/cassini-knowledge.md](guides/cassini-knowledge.md)

### Voice (tap to talk)
Tap the orb in Cassini. The phone turns what you say into text on the phone itself (Moonshine; speech-to-text on the desktop, Nemotron, is off since Dec 19), sends the text to the hub, and the reply is spoken on the phone that tapped last.

- **Where:** NixOS desktop (`nixos`). Voice `http://127.0.0.1:8092`, hub `http://127.0.0.1:8093`
- **Unit:** `jarvis-voice.service`, `jarvis-hub.service`. The hub starts after the voice and still starts if it is down
- **Restart:** `pkexec systemctl restart jarvis-hub.service` (and the same for `jarvis-voice`)
- **Health:** `curl -s http://127.0.0.1:8092/health` (503 while the voice is loading), `curl -s http://127.0.0.1:8093/v1/health`
- **Key file:** none for speech or voice. The live check reads `CASSINI_PIN` from the environment
- **Full guide:** [guides/cassini-voice.md](guides/cassini-voice.md)

### Jarvis's voice (Chatterbox TTS)
Text-to-speech for Jarvis: Chatterbox Turbo on the GTX 1660 SUPER, with an OpenAI-style speech API.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `jarvis-voice.service`
- **Restart:** `sudo systemctl restart jarvis-voice.service`
- **Health:** `curl -s http://127.0.0.1:8092/health`
- **Key file:** none (no API key yet)
- **Full guide:** [guides/jarvis-voice.md](guides/jarvis-voice.md)

### Jellyfin
Jellyfin is the home media server: it plays the TV shows, movies and music that Sonarr, Radarr and Lidarr put in the library.

- **Where:** NixOS desktop (`nixos`); http://nixos.taile9f484.ts.net:8096 (tailnet), http://192.168.50.101:8096 (home Wi-Fi)
- **Unit:** `jellyfin.service`
- **Restart:** `sudo systemctl restart jellyfin.service`
- **Health:** `systemctl status jellyfin.service --no-pager`
- **Key file:** none in the repo; the admin login lives in Jellyfin's own database
- **Full guide:** [guides/jellyfin.md](guides/jellyfin.md)

### Journal gateway (desktop)
`systemd-journal-gatewayd` is a small read-only web page that hands out the desktop's log lines (the systemd journal) over HTTP.

- **Where:** NixOS desktop (`nixos`); https://nixos.taile9f484.ts.net:19531/browse (tailnet only, **no sign-in**)
- **Unit:** `systemd-journal-gatewayd.socket` (starts `systemd-journal-gatewayd.service` on the first request)
- **Restart:** `pkexec systemctl restart systemd-journal-gatewayd.socket`
- **Health:** `systemctl status systemd-journal-gatewayd.socket --no-pager`
- **Key file:** none
- **Full guide:** [guides/journal-gateway-desktop.md](guides/journal-gateway-desktop.md)

### Ledger Rush release and signing
Two modules that keep the Ledger Rush game's signing key on this desktop and sign its releases here.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `ledger-rush-signing-key-check.service` (key check), `github-runner-ledger-rush.service` (the runner), `github-runner-ledger-rush-token.path` (starts the runner when the token appears)
- **Restart:** `sudo systemctl restart github-runner-ledger-rush.service`
- **Health:** `systemctl status ledger-rush-signing-key-check.service --no-pager`
- **Key file:** `secrets/ledger-rush-keystore.age` -> `/run/agenix/ledger-rush-keystore`; `secrets/ledger-rush-keystore-password.age` -> `/run/agenix/ledger-rush-keystore-password`; runner token `/var/lib/github-runner-auth/ledger-rush-token`
- **Full guide:** [guides/ledger-rush-release-and-signing.md](guides/ledger-rush-release-and-signing.md)

### Lidarr
Lidarr runs the music library: add an artist, and it finds albums through Prowlarr, downloads them with qBittorrent and files them in the music library.

- **Where:** NixOS desktop (`nixos`); http://nixos.taile9f484.ts.net:8686 (tailnet only)
- **Unit:** `lidarr.service`; `lidarr-drive.service` + `lidarr-drive.timer` (nightly copy)
- **Restart:** `sudo systemctl restart lidarr.service`
- **Health:** `systemctl status lidarr.service --no-pager`
- **Key file:** none in the repo; Lidarr's API key is in its `config.xml`; the Drive sign-in is in `rclone.conf`
- **Full guide:** [guides/lidarr.md](guides/lidarr.md)

### Loki
Loki stores every log line the desktop writes, for one year, so you can search them in [Grafana](guides/grafana.md).

- **Where:** NixOS desktop (`nixos`); API at https://nixos.taile9f484.ts.net:3100 (tailnet only, no sign-in, no web page; read logs in Grafana)
- **Unit:** `loki.service`
- **Restart:** `pkexec systemctl restart loki.service`
- **Health:** `curl -s http://127.0.0.1:3100/ready`
- **Key file:** none
- **Full guide:** [guides/loki.md](guides/loki.md)

### Media layout
This is the shared storage under the whole media stack: where downloads and the library live, how the USB game drive is shared with the apps, and how a request travels from Seerr to Jellyfin.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `vault-media.service` (the shared view), `media-directories.service` (creates folders), `media-stack-boot.timer` + `.service` (late-drive retry), `mnt-game\x2ddrive.mount`, `vault.mount`
- **Restart:** `sudo systemctl restart vault-media.service`
- **Health:** `findmnt /mnt/game-drive`
- **Key file:** none
- **Full guide:** [guides/media-layout.md](guides/media-layout.md)

### Message router
A small classifier on the CPU that reads each message you send the voice assistant and answers `phone` (the small model on your phone answers) or `flint` (wake Flint on Minty).

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `message-router.service`; training `message-router-train.service` + `message-router-train.timer`; `message-router-train-on-deploy.service`; one-off `message-router-compare.service`
- **Restart:** `sudo systemctl restart message-router.service`
- **Health:** `curl -s http://127.0.0.1:8091/health`
- **Key file:** none
- **Full guide:** [guides/message-router.md](guides/message-router.md)

### n8n
n8n is the workflow automation editor: you build workflows out of boxes ("nodes") that fetch, transform and send data.

- **Where:** NixOS desktop (`nixos`); https://nixos.taile9f484.ts.net:5678 (tailnet only)
- **Unit:** `n8n.service`
- **Restart:** `pkexec systemctl restart n8n.service`
- **Health:** `systemctl status n8n.service --no-pager`
- **Key file:** none in this repo. Credentials you save inside n8n live in n8n's own data
- **Full guide:** [guides/n8n.md](guides/n8n.md)

### n8n workflow export
Every night at 4 AM, a JSON copy of every n8n workflow, 30 nights kept: the safety net for letting Nod edit workflows.

- **Where:** NixOS desktop (`nixos`); saved in `/var/lib/private/n8n-export/` (root only)
- **Unit:** `n8n-export.service` + `n8n-export.timer`; `n8n-export-alert.service` posts a failed run to ntfy `backup`
- **Restart:** one-shot; run it now with `pkexec systemctl start n8n-export.service`
- **Health:** `systemctl status n8n-export.service --no-pager`
- **Key file:** none. Credentials are not in the export. Read a night with `n8n-export-copy`
- **Full guide:** [guides/n8n-export.md](guides/n8n-export.md)

### Nemotron Speech (live speech-to-text)
**Status: OFF since Dec 19, 2026.** Nemotron Speech Streaming EN 0.6B used to turn speech into text for the voice assistant; the Cassini app now does that on the phone, so the service is switched off (the module is kept). Set `my.services.nemotron-speech.enable = true` to bring it back.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `nemotron-speech.service`
- **Restart:** `pkexec systemctl restart nemotron-speech.service`
- **Health:** `curl -s http://127.0.0.1:8089/health`
- **Key file:** none (no key yet)
- **Full guide:** [guides/nemotron-speech.md](guides/nemotron-speech.md)

### MiniCPM-OCR (document OCR)
**Status: ON after the next deploy.** Recognition runs on the GTX 1660 SUPER next to Jarvis's voice (Q6_K, context 4,096, VRAM cap 1,900 MiB) and unloads the model after 5 idle minutes.

- **Where:** NixOS desktop (`nixos`); parse API on the tailnet at `https://nixos.taile9f484.ts.net:8113` once on
- **Units:** `minicpm-ocr.service` (recognition), `minicpm-ocr-parse.service` (layout + markdown)
- **Restart:** `pkexec systemctl restart minicpm-ocr.service minicpm-ocr-parse.service`
- **Health:** `curl -s http://127.0.0.1:8113/health` (parse API; does not wake a sleeping model)
- **Key file:** none
- **Full guide:** [guides/minicpm-ocr.md](guides/minicpm-ocr.md)

### NetworkManager
NetworkManager brings up the desktop's wired (and any Wi-Fi) connection and keeps it up.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `NetworkManager.service` (also `NetworkManager-wait-online.service` at boot)
- **Restart:** `sudo systemctl restart NetworkManager`
- **Health:** `systemctl status NetworkManager`
- **Key file:** none in the repo (Wi-Fi passwords, if any, live in NetworkManager's own store)
- **Full guide:** [guides/networkmanager.md](guides/networkmanager.md)

### nixctl-bridge
A small local command gate for the Discord operator.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `nixctl-bridge.service`
- **Restart:** `sudo systemctl restart nixctl-bridge.service`
- **Health:** `systemctl status nixctl-bridge.service --no-pager`
- **Key file:** `/var/lib/nixctl-bridge/token` (made on first start, mode 0600)
- **Full guide:** [guides/nixctl-bridge.md](guides/nixctl-bridge.md)

### nixctl
`nixctl` is the one command for looking at and changing this computer's NixOS config safely.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** none of its own; `apply` runs `nixctl-switch-to-configuration` and a `nixctl-revert` watcher as short-lived units
- **Restart:** nothing to restart (it is a command)
- **Health:** `nixctl status`
- **Key file:** none (it refuses edits under `secrets/`)
- **Full guide:** [guides/nixctl.md](guides/nixctl.md)

### Nod
Nod is n8n Labs' open-source personal agent (a research preview), self-hosted here as a trial.

- **Where:** NixOS desktop (`nixos`); https://nixos.taile9f484.ts.net:4310 (tailnet only)
- **Unit:** `nod-server.service` (runs the whole container stack); `nod-n8n-bridge.socket` (bridge to n8n, port 5690, Podman bridges only)
- **Restart:** `pkexec systemctl restart nod-server.service`
- **Health:** `systemctl status nod-server.service --no-pager`
- **Key file:** `/var/lib/nod-server/secrets.env` (root only; sign-in token, vault key, Postgres password). Optional model key file: `my.services.nod.model.keyFile` (not set). The n8n access token lives in Nod's own app settings, not in this repo
- **n8n hookup:** Nod's n8n app at `http://host.containers.internal:5690` with n8n's MCP access token, every workflow switched on, ask-first rule for publish, unpublish, archive and run; safety net is the [n8n workflow export](guides/n8n-export.md)
- **Full guide:** [guides/nod.md](guides/nod.md)

### ntfy
ntfy is the push-notification server for the phone.

- **Where:** NixOS desktop (`nixos`); https://nixos.taile9f484.ts.net:2586 (tailnet only)
- **Unit:** `ntfy-sh.service`
- **Restart:** `sudo systemctl restart ntfy-sh.service`
- **Health:** `systemctl status ntfy-sh.service --no-pager`
- **Key file:** `secrets/ntfy-auth.age` → `/run/agenix/ntfy-auth` (users, tokens, topic access); `secrets/ntfy-passwords.age` → `/run/agenix/ntfy-passwords` (the phone password and the `apps_token`). Both root only
- **Full guide:** [guides/ntfy.md](guides/ntfy.md)

### NVIDIA driver and GPUs
The desktop has two NVIDIA cards (6 GB each) plus Intel's built-in graphics.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** none of its own (kernel driver, loaded at boot because the desktop's X server setting uses `nvidia`)
- **Restart:** `sudo systemctl restart jarvis-voice.service`
- **Health:** `nvidia-smi`
- **Key file:** none
- **Full guide:** [guides/nvidia-and-gpus.md](guides/nvidia-and-gpus.md)

### OpenHands
OpenHands is your coding agent with a web page, running Qwen4 on Minty. The day copy is for you; the night copy is for the [overnight agent](guides/overnight-agent.md). **Neither copy ever asks before an action.** What limits them is the container: root is nobody on this desktop, the home network, tailnet and desktop are walled off (the internet, GitHub, PolyStrata, SearXNG and Crawl4AI are open), and they see only a few folders. Neither can push to GitHub: the day agent asks a helper to open pull requests.

- **Where:** NixOS desktop (`nixos`); https://nixos.taile9f484.ts.net:8100 (day) and :8101 (night), tailnet only
- **Use it:** open the page, start a chat. After a deploy, start a **New Chat** (a chat keeps the settings, skills and notes it started with). The agent writes `PLAN.md` first and ticks it off
- **Hook up (once):** `pkexec openhands-keys` (model key and two GitHub tokens), then the page's sign-in key from the full guide
- **Its folders:** `/home/rileyt/agent-projects` (day clones; don't run git or scripts in there yourself), `/home/rileyt/knowledge-base` (research notes with source links, both copies), read-only copies of Nix-forge and Cassini refreshed every 10 minutes
- **Tools inside:** one list, `modules/services/openhands/image/tools.list` (zip, 7-Zip, uv, Rust, ripgrep, fd, jq, Java, Gradle, Android SDK)
- **Start / stop / restart:** `pkexec systemctl restart podman-openhands-day.service` (same with `stop`, `start`, or `night`); the copies will not run without `openhands-wall.service`
- **Monitor:** `systemctl is-active podman-openhands-day.service`, `curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8100/canvas/`, `journalctl -u podman-openhands-day.service -b -n 50 --no-pager`
- **If the desktop's tailnet address ever changes:** `openhands-tailnet-check.service` goes red and ntfy tells you; set `my.services.openhands.wall.desktopTailnetIp` to the address it names
- **Prove the walls:** done by itself after every deploy (`openhands-verify.service`, ntfy topic `deploy` only on a failure). Last result, no root: `tail -n 3 /var/log/openhands-verify/latest.log` (ends `failed: 0`). Details: [openhands.md](guides/openhands.md#proved-after-every-deploy)
- **Key file:** `/var/lib/openhands/day/env` (root only, not in git): the page's sign-in key
- **Pull requests from the day agent:** ask it in the chat; if none appears, `journalctl -u openhands-pr-helper.service -n 20 --no-pager`
- **Full guide:** [guides/openhands.md](guides/openhands.md)

### OpenLogi
OpenLogi is the local manager for the Logitech MX Master 4 mouse: it sets the extra buttons and gestures, and shows the Actions Ring overlay.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** none set by this repo (the upstream module's `launchAtLogin` starts the agent at login; how it does that is not confirmed from the config)
- **Restart:** `pgrep -af openlogi`
- **Health:** `pgrep -af openlogi`
- **Key file:** none
- **Full guide:** [guides/openlogi.md](guides/openlogi.md)

### Pi coding agent
**Status: OFF.** `my.apps.pi.enable = false;` in `hosts/nixos/default.nix`, because Pi only talks to the Spark model server, and Spark was turned off on Dec 1 (it filled the GTX 1660 SUPER). Nothing was deleted.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** none (Spark's unit is `llama-cpp-spark.service`)
- **Restart:** `sudo systemctl restart llama-cpp-spark`
- **Health:** `grep -n -E 'apps\.pi\.enable|services\.spark\.enable' /etc/nixos/hosts/nixos/default.nix`
- **Key file:** `/run/agenix/llama-api-key` (from `secrets/llama-api-key.age`), read by `pi-spark-key`
- **Full guide:** [guides/pi-agent.md](guides/pi-agent.md)

### PIA VPN
A Private Internet Access WireGuard tunnel used only by the torrent side of the media stack.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `pia-wireguard.service`, `pia-client-refresh.service`, `pia-dns.service`, `pia-dns-vpn-route.service`, `prowlarr-vpn-route.service`, `pia-port-forward.service` + `.timer`, `pia-health.service` + `.timer`
- **Restart:** `sudo systemctl restart pia-wireguard.service`
- **Health:** `systemctl list-timers pia-health.timer pia-port-forward.timer --no-pager`
- **Key file:** `secrets/pia-credentials.age`, decrypted to `/run/agenix/pia-credentials` (line 1 username, line 2 password)
- **Full guide:** [guides/pia-vpn.md](guides/pia-vpn.md)

### Portainer and Podman
Podman is the container engine on the desktop (Riley's call, Dec 2: "Podman only", no Docker).

- **Where:** NixOS desktop (`nixos`); Portainer: https://nixos.taile9f484.ts.net:9443 (tailnet only). Podman: none (background engine)
- **Unit:** `podman.socket` and `podman.service` (engine API), `podman-portainer.service` (the Portainer container), `portainer-setup-code.service`, `portainer-setup-retry.timer`
- **Restart:** `sudo systemctl restart podman-portainer.service`
- **Health:** `systemctl status podman-portainer.service --no-pager`
- **Key file:** none of their own. The setup step reads `apps_token` from `/run/agenix/ntfy-passwords`
- **Full guide:** [guides/portainer-and-podman.md](guides/portainer-and-podman.md)

### PostgreSQL (the shared database server)
One PostgreSQL server holds the databases of Immich, FreshRSS and the Cassini hub.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** `postgresql.service`, `postgresql-setup.service` (makes databases and roles), both part of `postgresql.target`
- **Restart:** `sudo systemctl restart postgresql.service`
- **Health:** `systemctl status postgresql.service --no-pager`
- **Key file:** none. Every app signs in with peer auth (its Linux user name is its database role), so there are no database passwords
- **Full guide:** [guides/postgresql.md](guides/postgresql.md)

### Prometheus and the node exporter
Prometheus stores the desktop's machine stats (CPU, memory, disks, network, failed services) for one year.

- **Where:** NixOS desktop (`nixos`); https://nixos.taile9f484.ts.net:9090 and node exporter https://nixos.taile9f484.ts.net:9100/metrics (tailnet only, no sign-in)
- **Unit:** `prometheus.service`, `prometheus-node-exporter.service`
- **Restart:** `pkexec systemctl restart prometheus.service`
- **Health:** `curl -s http://127.0.0.1:9090/-/ready`
- **Key file:** none
- **Full guide:** [guides/prometheus.md](guides/prometheus.md)

### Prowlarr
Prowlarr keeps the list of torrent indexers (search sites) in one place and hands them to Sonarr, Radarr and Lidarr.

- **Where:** NixOS desktop (`nixos`); http://nixos.taile9f484.ts.net:9696 (tailnet only)
- **Unit:** `prowlarr.service`, `prowlarr-vpn-route.service` (its VPN routing)
- **Restart:** `sudo systemctl restart prowlarr.service`
- **Health:** `systemctl status prowlarr.service --no-pager`
- **Key file:** none in the repo; indexer logins and API keys live in Prowlarr's database
- **Full guide:** [guides/prowlarr.md](guides/prowlarr.md)

### qBittorrent
qBittorrent is the torrent client.

- **Where:** NixOS desktop (`nixos`); http://nixos.taile9f484.ts.net:8080 (tailnet only, asks for the WebUI login)
- **Unit:** `qbittorrent.service`; `qbittorrent-prefer-video.service` + `.timer` (queue helper, every minute)
- **Restart:** `pkexec systemctl restart qbittorrent.service`
- **Health:** `systemctl status qbittorrent.service --no-pager`
- **Key file:** WebUI user and password hash saved in `/var/lib/qBittorrent/qBittorrent/config/webui-username-line` and `webui-password-line` (never in Git)
- **Full guide:** [guides/qbittorrent.md](guides/qbittorrent.md)

### Qwen Code
Qwen's terminal coding agent, using Qwen3.6 on Minty through PolyStrata. It has the same Android test tools as Claude Code, so Qwen3.6 can test apps on the emulator and the Fold.

- **Where:** NixOS desktop (`nixos`); the model runs on Minty
- **Unit:** none (commands you run: `qwen`, `qwen-code-setup`)
- **Restart:** quit and run `qwen` again
- **Health:** `qwen mcp list` (phone tools) and `qwen-code-setup` (key and PolyStrata reachable)
- **Key file:** `~/.config/polystrata/api-key` on the desktop, a copy of Minty's
- **Full guide:** [guides/qwen-code.md](guides/qwen-code.md)

### Radarr
Radarr runs the movie library: it tracks the movies Riley wants, asks Prowlarr for torrents, sends them to qBittorrent, and moves finished movies into the movie library for Jellyfin.

- **Where:** NixOS desktop (`nixos`); http://nixos.taile9f484.ts.net:7878 (tailnet only)
- **Unit:** `radarr.service`
- **Restart:** `sudo systemctl restart radarr.service`
- **Health:** `systemctl status radarr.service --no-pager`
- **Key file:** none in the repo; Radarr's API key is in its `config.xml`
- **Full guide:** [guides/radarr.md](guides/radarr.md)

### SearXNG
SearXNG is a private search page and search API: it asks many search engines at once and keeps no account or history. Agents call it for JSON results; you can use it in the browser too.

- **Where:** NixOS desktop (`nixos`); https://nixos.taile9f484.ts.net:8888 (tailnet only, no sign-in)
- **Unit:** `searx.service`; helpers `searx-init.service` (writes the settings at start), `searxng-secret.service` (makes the secret key once)
- **Restart:** `pkexec systemctl restart searx.service`
- **Health:** `curl -s http://127.0.0.1:8888/healthz`
- **Key file:** `/var/lib/searxng-secret/env` (made once, not in git): the secret key. Nothing to paste
- **Full guide:** [guides/searxng.md](guides/searxng.md)

### Seerr
Seerr (formerly Jellyseerr) is the request page: pick a show or movie, and it hands the request to Sonarr or Radarr.

- **Where:** NixOS desktop (`nixos`); http://nixos.taile9f484.ts.net:5055 (tailnet only)
- **Unit:** `seerr.service` (expected name from the stock module; confirm with the command under "Health and logs")
- **Restart:** `sudo systemctl restart seerr.service`
- **Health:** `systemctl list-units --all --no-pager 'seerr*' 'jellyseerr*'`
- **Key file:** none in the repo; the API keys it uses for Jellyfin, Sonarr and Radarr live in its own settings
- **Full guide:** [guides/seerr.md](guides/seerr.md)

### Sonarr
Sonarr runs the TV library: it tracks the shows Riley wants, asks Prowlarr for torrents, sends them to qBittorrent, and moves finished episodes into the TV library for Jellyfin.

- **Where:** NixOS desktop (`nixos`); http://nixos.taile9f484.ts.net:8989 (tailnet only)
- **Unit:** `sonarr.service`
- **Restart:** `sudo systemctl restart sonarr.service`
- **Health:** `systemctl status sonarr.service --no-pager`
- **Key file:** none in the repo; Sonarr's API key is in `config.xml` (never paste it anywhere)
- **Full guide:** [guides/sonarr.md](guides/sonarr.md)

### Spark (Spark-X2.6-4B llama.cpp server)
**Status: OFF since Dec 1 2026** (your call: it filled the GTX 1660 SUPER). Nothing was deleted. Spark is a local chat model, Spark-X2.6-4B, served by llama.cpp with a DSpark drafter for faster answers; the [Pi coding agent](guides/pi-agent.md) used it and is off with it.

- **Where:** NixOS desktop (`nixos`); `https://nixos.taile9f484.ts.net:8083` (tailnet only, once on)
- **Unit:** `llama-cpp-spark.service` (does not exist while off)
- **Restart:** `sudo systemctl restart llama-cpp-spark.service`
- **Health:** `systemctl is-active llama-cpp-spark.service`
- **Key file:** `secrets/llama-api-key.age` -> `/run/agenix/llama-api-key` (mode 0440, group `users`)
- **Full guide:** [guides/spark.md](guides/spark.md)

### Rust game server
A Rust dedicated server with Carbon: everything 10000x, 500,000,000 stacks for anything that stacks, instant crafting, `/mymini` minicopters, a 144-slot `/backpack` kept on death, 3000 map, 10 slots, tailnet only.

- **Where:** NixOS desktop (`nixos`); join in Rust with F1 then `client.connect 100.84.132.3:28015` (tailnet only). Easy Anti-Cheat is off on the server, because it doesn't run on Linux; on a Linux PC set Rust's Steam Launch Options to `bash -c 'exec "${@/Rust.exe/RustClient.exe}"' -- %command%` first
- **Unit:** `rust-server.service` (the game), `rust-server-update.service` (SteamCMD, Carbon and plugins, before each start), `rust-server-apply.service` (after each start: reloads the Carbon modules and plugins over RCON, grants plugin permissions), `rust-server-rates.path` (applies changed config files live), `rust-server-wipe-restart.timer` (restart on wipe day, first Thursday 2 PM)
- **Owner (admin):** SteamID64s in the `owners` list in `modules/gaming/rust-server.nix`, written into `users.cfg` before each start (guide Step 3)
- **Use in game:** `/mymini` (minicopter, every 10 s, 1000 fuel), `/fmini` (bring it to you), `/nomini` (remove it), `/backpack` (144 slots, kept on death)
- **Restart:** `pkexec systemctl restart rust-server` (installs Rust and Carbon updates too, unless it updated under an hour ago; missing plugins download either way); `pkexec systemctl start rust-server-wipe-restart` restarts with a forced update
- **Health:** `systemctl status rust-server --no-pager` and `journalctl -u rust-server -n 50 --no-pager`; `pkexec journalctl -u rust-server-apply -n 80 --no-pager` ends with a table showing Gather and Stack Manager `True`. Gather at 1x means BetterLoot's gather overrides are back on (guide, "Why gather was 1x")
- **Key file:** `/var/lib/rust-server/rcon-password` (made on first start, never in the repo)
- **Full guide:** [guides/rust-server.md](guides/rust-server.md)

### Steam
Steam is installed from Nix.

- **Where:** NixOS desktop (`nixos`)
- **Unit:** none (folders are made by systemd-tmpfiles at boot)
- **Restart:** `steam`
- **Health:** `command -v steam`
- **Key file:** none (your Steam login lives inside Steam)
- **Full guide:** [guides/steam-desktop.md](guides/steam-desktop.md)

### Uptime Kuma
Uptime Kuma checks that services answer (web pages, ports, pings) and shows the history on a dashboard and on status pages.

- **Where:** NixOS desktop (`nixos`); https://nixos.taile9f484.ts.net:3001 (tailnet only)
- **Unit:** `uptime-kuma.service`
- **Restart:** `sudo systemctl restart uptime-kuma.service`
- **Health:** `systemctl status uptime-kuma.service --no-pager`
- **Key file:** none in this repo. Your Kuma login and the ntfy token you paste in are stored in Kuma's database
- **Full guide:** [guides/uptime-kuma.md](guides/uptime-kuma.md)

### Vaultwarden
Vaultwarden is a Bitwarden-compatible password server.

- **Where:** NixOS desktop (`nixos`); https://nixos.taile9f484.ts.net:8222 (tailnet only)
- **Unit:** `vaultwarden.service`; nightly copy `backup-vaultwarden.timer` / `backup-vaultwarden.service`
- **Restart:** `sudo systemctl restart vaultwarden.service`
- **Health:** `systemctl status vaultwarden.service --no-pager`
- **Key file:** none in this repo. Your vault is encrypted with your master password, which only you know
- **Full guide:** [guides/vaultwarden.md](guides/vaultwarden.md)

### What's running
A read-only page of every service, container and listening program, who started each one and which file it came from. Red means crashed or stopped, purple means nothing in your config put it there. Same page for Minty, without the config check.

- **Where:** <https://nixos.taile9f484.ts.net:8098> and, for Minty, <https://rileys-minty.taile9f484.ts.net:8098> (tailnet only)
- **Unit:** `whats-running`, `whats-running-collect` (both computers)
- **Restart:** `pkexec systemctl restart whats-running-collect whats-running`
- **Health:** `systemctl is-active whats-running whats-running-collect`
- **Minty install:** `bash minty/whats-running/install.sh` from a Nix-forge clone
- **Key file:** none
- **Full guide:** [guides/whats-running.md](guides/whats-running.md)

## Minty

### Agent skills (Qwen Code, opencode, Claude Code, Cursor)
Short skills that teach your local agents your setup, one area each (machines, local models, desktop changes, phone tools, services, the app repos), with `my-setup` as the index. Qwen Code, opencode and the overnight agent load only the one a task needs. `cassini-feature-add` takes one Cassini feature from your idea to the Fold while you're at the computer.

- **Where:** Minty; files in `~/Nix-forge/agent-skills/skills/`, linked into `~/.qwen/skills/`, `~/.config/opencode/skills/` and `~/.claude/skills/` (Claude Code and Cursor)
- **Use:** nothing to do; ask as usual. Update with `git -C ~/Nix-forge pull`; after a pull that adds a skill, `bash ~/Nix-forge/minty/agent-skills/link-skills.sh`
- **Health:** `bash ~/Nix-forge/minty/agent-skills/link-skills.sh --check` ends in `RESULT: OK`
- **Key file:** none
- **Full guide:** [guides/agent-skills.md](guides/agent-skills.md)

### GitHub keys on Minty
SSH keys that let Minty pull and push your GitHub repos, for you and for local agents (opencode, Qwen4).

- **Where:** Minty; account key `~/.ssh/github_minty` (push + pull, all repos), read-only deploy key `~/.ssh/nixforge_deploy` (Nix-forge only); `~/.ssh/config` picks them
- **Use:** `git -C ~/Nix-forge pull`; push only work branches, then open a PR
- **Health:** `ssh -T git@github.com` says "successfully authenticated"; `git -C ~/Nix-forge push --dry-run origin HEAD` shows no "Permission denied"
- **Commits:** set `git config --global user.name` and `user.email` once (empty for now)
- **Full guide:** [guides/minty-github-keys.md](guides/minty-github-keys.md)

### Hermes agent
Hermes is an AI agent you text through a chat app (you picked Discord) that runs tasks on Minty's terminal.

- **Where:** Minty (`rileys-minty`, user `riley`); http://127.0.0.1:58275 (Minty only; no sign-in)
- **Unit:** `hermes-gateway.service` (user unit) → `~/.hermes/hermes-agent/.hermes/bin/hermes gateway run`
- **Restart:** `systemctl --user restart hermes-gateway`
- **Health:** `systemctl --user status hermes-gateway --no-pager`
- **Key file:** `~/.hermes/.env`, `~/.hermes/auth.json` (paths only)
- **Full guide:** [guides/hermes-agent.md](guides/hermes-agent.md)

### Journal gateway on Minty
Serves Minty's system logs over HTTP so the desktop's tools can read them.

- **Where:** Minty; http://100.117.150.108:19531 (tailnet only, plain HTTP, **no password**)
- **Unit:** `systemd-journal-gatewayd.socket` (system)
- **Restart:** `sudo systemctl restart systemd-journal-gatewayd.socket`
- **Health:** `systemctl status systemd-journal-gatewayd.socket --no-pager`
- **Full guide:** [guides/journal-gateway-minty.md](guides/journal-gateway-minty.md)

### Minty command-line tools
The coding agents and helpers in your terminal.

- **Where:** Minty
- **Restart:** nothing to restart (commands)
- **Health:** `for c in claude cursor-agent agy zed uv llama; do printf '%s: ' $c; $c --version 2>&1 | head -1; done`
- **Full guide:** [guides/minty-cli-tools.md](guides/minty-cli-tools.md)

### Minty: smaller pieces


- **Where:** Minty
- **Restart:** see each part in the guide
- **Health:** `systemctl status bluetooth-unblock --no-pager`
- **Full guide:** [guides/minty-misc.md](guides/minty-misc.md)

### MX Bikes mods (mxb-install and mxb-mcp)
MX Bikes runs through Steam with Proton on Minty.

- **Where:** Minty (`rileys-minty`, user `riley`)
- **Restart:** `systemctl --user restart mxb-mcp`
- **Health:** `mxb-install doctor`
- **Full guide:** [guides/mx-bikes-mods.md](guides/mx-bikes-mods.md)

### Node exporter on Minty
Publishes Minty's CPU, memory, disk and systemd figures for Prometheus.

- **Where:** Minty; http://100.117.150.108:9100/metrics (listens on every address, no password)
- **Unit:** `prometheus-node-exporter.service` (system), args in `/etc/default/prometheus-node-exporter` (`--collector.systemd`)
- **Restart:** `systemctl status prometheus-node-exporter --no-pager`
- **Health:** `systemctl status prometheus-node-exporter --no-pager`
- **Full guide:** [guides/node-exporter-minty.md](guides/node-exporter-minty.md)

### Open WebUI, Docker and the compose apps
Open WebUI is a ChatGPT-style web page for local models.

- **Where:** Minty (`rileys-minty`, user `riley`); http://127.0.0.1:3000 on Minty, or http://100.117.150.108:3000 from the tailnet
- **Restart:** `sudo docker --context default ps -a`
- **Health:** `curl -s http://127.0.0.1:3000/health`
- **Full guide:** [guides/open-webui.md](guides/open-webui.md)

### opencode
opencode is a terminal and web coding agent, hooked to your own models on PolyStrata (Qwen4 by default; Qwen3.6 for prose and Flint on request).

- **Where:** Minty; run `opencode` in a project folder (`~/.opencode/bin/opencode` in scripts). Config `~/.config/opencode/opencode.json`; background server `opencode serve --service` on http://127.0.0.1:49374, **no systemd unit**
- **Use:** `opencode` opens on Qwen4; `/models` (or Ctrl+X, M) switches to Qwen3.6 (prose, 128K context) or Flint, or to a set context size (e.g. "Qwen3.6 (prose) 64K"); one-shot: `opencode run "prompt"`
- **Restart:** after config edits `opencode reload`; server: `pgrep -af 'opencode serve'`
- **Skills:** your agent-skills (profile + every skill) load from `~/.config/opencode/skills/` and `AGENTS.md`, symlinked to the Nix-forge clone; `git pull` there updates them. See [Agent skills](guides/agent-skills.md)
- **Health:** `~/.opencode/bin/opencode models | grep polystrata` lists 11 models (3 base + 8 context sizes); logs `~/.local/share/opencode/log/opencode.log`
- **Full guide:** [guides/opencode.md](guides/opencode.md)

### Overnight agent
The overnight agent works through your `overnight` GitHub issues, then Cassini's build plan, while you sleep: Minty wakes and signals the desktop, Qwen4 codes in the night copy of OpenHands, a script opens the PR, Qwen3.6 posts a short report, and you merge or reply with changes. Problems it finds become `overnight-found` issues that wait for your OK.

- **Where:** NixOS desktop (the work), Minty (2:00 wake, start signal, the model). Starts after 30 idle minutes on Minty, stops at 8:00, 2 h per task
- **Unit:** desktop `openhands-overnight.service` and `.path`; Minty `overnight-agent-wake.timer` and `.service` (system), `overnight-agent.service` (user: use `systemctl --user`)
- **Use:** add an issue labeled `overnight` (Nix-forge or Cassini); approve one of its finds by adding `overnight`, or close it to say no; comment on its PR to ask for changes; run now with `pkexec systemctl start --no-block openhands-overnight.service` on the desktop
- **Watch:** https://nixos.taile9f484.ts.net:8101, or `journalctl -u openhands-overnight.service -f`
- **Stop:** `pkexec systemctl stop openhands-overnight.service`, then `pkexec systemctl restart podman-openhands-night.service`; timer off (on Minty): `pkexec systemctl disable --now overnight-agent-wake.timer`
- **Health:** `pkexec systemctl start openhands-overnight-check.service`; logs `/var/lib/openhands/overnight/logs/<date>/run.log`
- **Alerts:** ntfy topic `overnight`, only when something fails
- **Screen tests:** Cassini work tests on the desktop's emulator (the Fold only while plugged in), with a key that can only run the phone tools. Uninstall and wipe tools are refused, and Maestro is left out. A plugged-in Fold is fully usable by the night copy (install, open apps, tap), so unplug it at night unless you want that
- **Blocked changes:** a change to protected files is posted as an issue "Needs your ok: ..."; nothing is applied
- **Full guide:** [guides/overnight-agent.md](guides/overnight-agent.md)

### PolyStrata
PolyStrata is the one local model server on Minty: Qwen4 (coding), Qwen3.6 (prose, also reads pictures) and Flint, one loaded at a time.

- **Where:** Minty (`rileys-minty`, user `riley`); https://rileys-minty.taile9f484.ts.net:8090 (tailnet only, through Tailscale Serve)
- **Unit:** `polystrata.service` (user unit: use `systemctl --user`)
- **Restart:** `systemctl --user restart polystrata`
- **Health:** `systemctl --user status polystrata --no-pager`
- **Key file:** `~/.config/polystrata/api-key` (mode 600)
- **Qwen4:** `qwen4-35b-a3b-ista-iq3xxs-q8t`, ISTA IQ3_XXS with Unsloth's Q8_0 table (since Dec 6); the old name still works; rollback steps in the full guide
- **Qwen3.6 context:** 128K tokens (since Dec 6); a chat longer than that gets a clear error
- **Context sizes (since Dec 7):** add `-32k`/`-64k`/`-128k` to the Qwen3.6 name, `-64k`/`-128k`/`-256k`/`-512k`/`-1m` to Qwen4's (512K and 1M since Dec 8; a 480K prompt takes about 33 min to read, and past 512K is untested), `-64k`/`-128k` to Flint's, e.g. `qwen4-35b-a3b-ista-iq3xxs-q8t-64k`; same model, one config file per size; switching sizes reloads the model
- **Pictures:** Qwen3.6 only, sent as an OpenAI `image_url` part (base64); reader on the CPU, no GPU memory; picture limit 1024 tokens, so 9 px text reads, and a picture request takes about 20 to 25 s
- **Full guide:** [guides/polystrata.md](guides/polystrata.md)

### Qwen connector for Claude (qwen-mcp)
Lets Claude, cloud threads included, ask Qwen4 and Qwen3.6 on Minty or have read-only Qwen Code look through a folder, without a Claude Code session. Public through Tailscale Funnel, behind a GitHub sign-in that only lets your account in.

- **Where:** Minty; https://rileys-minty.taile9f484.ts.net/mcp (public, GitHub sign-in); the program listens on `127.0.0.1:8096`
- **Unit:** `qwen-mcp.service` (user: use `systemctl --user`)
- **Restart:** `systemctl --user restart qwen-mcp`
- **Health:** `systemctl --user status qwen-mcp --no-pager`; a POST to the URL without sign-in gives `401`
- **Key file:** `~/.config/qwen-mcp/` (GitHub Client ID and secret, signing key; mode 600)
- **Install:** `bash minty/qwen-mcp/install.sh`, then the GitHub app steps in the guide
- **Full guide:** [guides/qwen-mcp.md](guides/qwen-mcp.md)

### Qwen Code from the phone (qwen serve)
Qwen Code on Minty as an always-on web page, so you can tell it what to do from the Fold over Tailscale. Same settings, rules and skills as Minty's terminal Qwen Code; chats are saved.

- **Where:** Minty; https://rileys-minty.taile9f484.ts.net:4170 (tailnet only, HTTPS with Tailscale's certificate). Open it with your phone link, which holds the token
- **Unit:** `qwen-serve.service` (user: use `systemctl --user`); `qwen-serve-cert.timer` (system, daily certificate check)
- **Restart:** `systemctl --user restart qwen-serve`
- **Health:** `systemctl --user status qwen-serve --no-pager`; logs `journalctl --user -u qwen-serve -n 50`
- **Approval mode:** Auto (set in `~/.qwen/settings.json`, shared with terminal Qwen Code)
- **Key file:** `~/.config/qwen-serve/token` (mode 600); phone link `~/.config/qwen-serve/phone-link`
- **Install:** `pkexec apt install qrencode`, then `bash minty/qwen-serve/install.sh`
- **Phone QR codes:** `bash minty/qwen-serve/phone-qr.sh` (code 1 opens the page signed in; code 2 is the token for the page's token box). Bookmark the page in Chrome right after scanning code 1; the bookmark gets you back in after closing the tab (tested Dec 8). The token itself never changes on its own
- **Full guide:** [guides/qwen-serve.md](guides/qwen-serve.md)

### Strata Terminal
Strata Terminal is the desktop app from the Strata project, separate from [PolyStrata](guides/polystrata.md) (the server you use).

- **Where:** Minty
- **Restart:** close the app (no service)
- **Health:** `strata --version`
- **Full guide:** [guides/strata-terminal.md](guides/strata-terminal.md)

### Timeshift
Timeshift takes system snapshots so you can roll Minty back after a bad update.

- **Where:** Minty
- **Restart:** nothing to restart (runs hourly from cron)
- **Health:** `ls /timeshift/snapshots`
- **Full guide:** [guides/timeshift.md](guides/timeshift.md)

### Unsloth Studio and the old Flint servers
Before PolyStrata, Flint ran in Unsloth Studio (port 8888) or its own llama-server (port 8080).

- **Where:** Minty
- **Unit:** `unsloth-flint.service` (user) → `~/flint/bin/start-unsloth.sh` | `flint.service` (user) → `~/flint-llamacpp/start-flint.sh`
- **Restart:** `systemctl --user stop polystrata && systemctl --user start unsloth-flint` (swap in)
- **Health:** `systemctl --user status unsloth-flint flint --no-pager`
- **Full guide:** [guides/unsloth-studio-and-flint.md](guides/unsloth-studio-and-flint.md)


## Pi

### Pi-hole
Pi-hole is your network's DNS server and ad blocker.

- **Where:** Raspberry Pi (`raspberrypi`, user `rileyt`, LAN 192.168.50.112, tailnet 100.96.188.54); http://192.168.50.112/admin (302 to the login page)
- **Unit:** `pihole-FTL.service` (system)
- **Restart:** `sudo systemctl restart pihole-FTL`
- **Health:** `pihole status`
- **Full guide:** [guides/pi-hole.md](guides/pi-hole.md)


## Phone

### Phone (Galaxy Z Fold7)
Nothing here was checked on the phone itself; it comes from the other devices' view of it and the repos.

- **Where:** Samsung Galaxy Z Fold7 (`rileys-z-fold7` on the tailnet)
- **Restart:** n/a
- **Health:** open the Tailscale and KDE Connect apps
- **Full guide:** [guides/phone.md](guides/phone.md)

