# NixOS config

Change this computer only with `nixctl` (run `nixctl help`). Start with `nixctl map`.
Use the nixos-managing skill. Every nixctl output ends with RESULT: and usually NEXT: lines; do what NEXT says.
Never run nixos-rebuild or sudo yourself. If a task needs root, use `pkexec`.

These rules come from the chats on this machine (2026-06-29 through 2026-11-03). The service list in this file was checked against the running modules on 2026-11-10. `lessons.md` is the matching list of what went wrong and what fixed it. When a rule here and a chat disagree, the newer chat wins. When Riley says something in the moment, that wins over both.

## Before editing

1. Run `nixctl map` and read the module that owns the thing being changed. One feature lives in one file. The arr stack, including qBittorrent, lives under `modules/services/arr/`. Jellyfin is its own module.
2. Run `nixctl option NAME` before writing an option. A guessed name that does not exist fails the build.
3. New files are invisible to the flake until they are tracked. `nixctl` stages them. A hand-run `nix flake check` or `nix build` on an untracked file fails as if the file were missing.
4. Edit only `modules/` and `hosts/`. Leave `hardware-configuration.nix`, `system.stateVersion`, `secrets/`, `flake.lock`, `flake.nix`, and `tools/` alone.
5. Ask before a destructive step: wiping home, deleting `/var/lib/<service>`, garbage-collecting generations, rolling back, or removing a service that holds data. Push only when Riley asks.
6. After a meaningful change, update the matching docs in the same step: `README.md`, module comments, this file, and `lessons.md` when something broke and got fixed.

## Git and deploy

Repo: `riley1802/Nix-forge`.

1. Commit on `staging`, push `staging`. A pull request goes into `staging`, never `main`; `pr-base.yml` marks a PR into `main` red.
2. `.github/workflows/check.yml` on the self-hosted runner `nixos` (label `nix-forge`) runs lint, build, then promote.
3. Green promote fast-forwards `main` to that commit.
4. Comin polls `main` every 60 seconds and switches this host.

Undo: `git revert` on `staging` and push. Never force-push `main` (Comin refuses it).

Riley's push rule still applies: agents push only when he asks. `nixctl apply` may commit locally and does not push.

## Commands that have failed here

- `pkexec` is how root work runs. `sudo` from an agent shell has no TTY. `pkexec` also drops `PATH`, so a command that needs `jq`, `wg`, or `bash` is `pkexec env "PATH=$PATH" …`, or a script under `/run/current-system/sw/bin`.
- `nixctl apply` is the rebuild. The one-time exception is the bootstrap, before nixctl exists: `pkexec nixos-rebuild switch --flake /etc/nixos`. A relative flake path (`.#nixos`) fails because pkexec starts in the wrong directory.
- Bare `nix fmt` with no path has hung this repo for many minutes. Format with `nix fmt .` or an explicit path. `nix fmt` can also break a Nix `''` string that contains another `''`. Check again after formatting.
- `nixctl apply` builds, tests, and keeps the generation only if no new unit is broken. Read the last lines. `RESULT: FAIL` means stop and follow `NEXT:`.
- A `switch` that errors while reloading the live NTFS game drive is not a failed generation. ntfs-3g cannot remount a volume that is already mounted.
- The graphical session can block `reboot` with a logind inhibitor. The menu reboot works. From a shell, `pkexec systemctl reboot -i`.
- The agent shell often has no `python3` or `jq` on `PATH`. Use `/run/current-system/sw/bin` or a store path.
- `uv` is installed system-wide and is the default for Python projects and tools. Use `uv init`, `uv add`, `uv sync`, `uv run`, and `uv tool` instead of direct `pip`; Nix still owns system-level Python packages and services.

## This computer

- Host `nixos`, user `rileyt`, timezone `America/Chicago`. The laptop on the tailnet is `rileys-minty`, account `riley`. `ssh laptop` is that account, not `rileyt`.
- Home Manager for `rileyt` lives in `hosts/nixos/home.nix`; global wiring is `modules/core/home.nix`. It activates only on `nixctl apply`, not `home-manager switch`. Do not add Home Manager files under `modules/` except `modules/core/home.nix`. `~/.config/rclone/rclone.conf` stays unmanaged. Git name, email, and the gh alias `co` are in `hosts/nixos/home.nix`; apply links `~/.gitconfig` to that file and keeps the old one as `~/.gitconfig.backup`. Leave `~/.config/gh/hosts.yml` unmanaged. The laptop public key is `users.users.<user>.openssh.authorizedKeys.keys` in `modules/network/openssh.nix`. Do not import Cursor settings, Plasma rc files, GTK settings, OpenLogi `config.toml`, mimeapps.list, user-dirs, or rclone into Home Manager; those programs rewrite the files.
- Desktop is KDE Plasma 6 on Wayland with SDDM. KWin is pinned to the RTX 3050 with `KWIN_DRM_DEVICES=/run/display-gpu`, a symlink to `/dev/dri/by-path/pci-0000:02:00.0-card`. The by-path node itself must not be that variable: KWin splits it on `:`. Plasma (X11) is in the SDDM menu. Cinnamon remains in `modules/desktop/cinnamon.nix` and is off; do not enable it while Plasma is on, because each one starts its own display manager. GNOME was the first desktop. There is no Pi host in this repo.
- Two NVIDIA cards, 6 GB each. The RTX 3050 drives the displays. The GTX 1660 SUPER is the second card.
- Monitors are dual 2560×1440 and can sit at 60 Hz while the panel is 144 Hz. Pointer stutter has also been a USB receiver dongle, and a burst stall when Jellyfin transcode plus the USB game drive saturated the bus. Check the dongle, refresh rates, and disk stalls before changing the compositor.
- Chrome's secure DNS stays off. With it on, Chrome asks Cloudflare and cannot resolve `nixos.taile9f484.ts.net`. MagicDNS names for `taile9f484.ts.net` go through dnsproxy to `100.100.100.100`. Tailscale's own DNS client stays off so it does not replace that forwarder.
- `*.ts.net` in Chrome is HTTPS-only. `http://nixos.taile9f484.ts.net:PORT` times out. Tailscale Serve terminates TLS. The app itself listens on `127.0.0.1`.

## Homepage rule (Riley, Dec 6 2026)

Every service on any of Riley's devices (this desktop, Minty, the Pi) that is reachable on Tailscale has a card on Homepage (`modules/services/homepage.nix`, https://nixos.taile9f484.ts.net:3010). Services that are not on Tailscale stay off it. Every service that can be on Tailscale should be.

1. Adding, moving, renaming or removing a service on any device means updating its Homepage card in the same change: href (Serve HTTPS address, or the tailnet IP for plain HTTP), siteMonitor (loopback URL for desktop services), group, and the services table in `docs/guides/homepage.md`.
2. A service that could be on Tailscale but isn't: list it for Riley. Don't publish it yourself.
3. Groups stay in his order: Media, Infra, AI, GitHub, Devices. Official widgets only, no custom CSS or JS, white icons from the `icons` list in the module, nothing loaded from outside services, no orange.

## How a service is published

- Bind the app to loopback. Open the port on `tailscale0` only. Add the route in the single Tailscale Serve unit. A second unit that also writes Serve config races the first and drops routes at boot.
- `openFirewall = true` opens the home LAN. That is a separate decision. SSH is tailnet-only.
- Containers run on Podman. Publish every port as `127.0.0.1:HOST:CONTAINER`. Podman's port rules skip the NixOS firewall, so a port published on every address is on the LAN even when the firewall looks closed; `modules/services/podman.nix` fails the build for any other form.
- Accounts for Uptime Kuma and Immich live under `/var/lib/…`. Nix does not own those databases. Edit them with the app's own UI or its database, with the service stopped when the file is sqlite.
- After an agenix edit, the running service still has the old `/run/agenix` file until `nixctl apply`. A restart alone does not re-decrypt.
- Edit secrets with `agenix` from `/etc/nixos` and `AGENIX_RULES=secrets/secrets.nix`. A non-interactive `EDITOR=cp` can encrypt an empty file. Encrypted `.age` files are tracked. `secrets/result` is a build symlink and stays untracked. Never print plaintext, tokens, or password hashes.

## Disks

- `/vault` is the ext4 disk labeled vault. Its mount parent stays `root:root`. systemd tmpfiles refuse to create directories there otherwise ("unsafe path transition"). `/vault/media` is a bindfs view of the game drive, group `media`, mode `0770`. `mirror-only=@media` left the group as `users` and Sonarr and Lidarr could not see the download folders.
- `/data` is the Samsung 256 GB NVMe (UUID `b4205a07-a02d-4812-90bc-827d72a56683`). It is owned by rileyt and is Cassini's home for non-default data (`services/cassini-data`: `/data/knowledge`, the Postgres tablespace `cassini_index` in `/data/postgres-index`, `/data/cache`, and `/data/mail`). Core records stay in the shared Postgres on `/`. The backup copies `/data` but skips mail, the index tablespace and cache. Put new Cassini data folders in that module, not ad hoc. The 8 GB swap on the same disk stays unused.
- Agent access (`infra/agent-access`, Dec 18 2026): for the units listed in `docs/guides/agent-access.md` (Cassini and Jarvis services, `av1-loop` and its timer), run plain `systemctl start|stop|restart|reset-failed UNIT` as rileyt: no password, and no pkexec needed. For any other unit, or any other action, use `pkexec` as before. There is no passwordless sudo or root. `psql -d jarvis` as rileyt is a read-only role (the sign-in tables are hidden); there is no general `psql` as postgres without pkexec. Add a unit to the list only by PR.
- "0 B free" on `/vault` has meant the filesystem was full, with the last free blocks inside ext4's reserved space, which non-root services cannot use. Check `df` and reserved blocks before treating it as an unmounted disk.
- Sonarr and Radarr hardlink imports. A download and a library file can be one inode. Adding the two directory sizes double-counts.
- The 4 TB game drive is NTFS at `/mnt/game-drive`, mounted with ntfs-3g so the existing "old stuff" directory stays rileyt-only. Apps keep using `/vault/media/…`, which is a view onto the game drive. The unit name for that mount is escaped: `mnt-game\x2ddrive.mount`.
- Immich photos stay on `/vault/immich` (ext4). Dropping files into the upload directory does not show them. An external library is a scan of a directory the `immich` user can read. Copying onto NTFS and chmodding it does not do that.
- ntfs-3g shows one mode for the whole volume. chmod on it is a no-op.

## Media stack and PIA

- qBittorrent is the torrent client. PIA WireGuard (`pia` interface, table 51820) is the torrent path. Tailscale is the remote-UI path. They are different.
- `RestrictNetworkInterfaces` records the interface index when the process starts. If Prowlarr or qBittorrent starts before `pia` exists, the allow-list ignores `pia` and traffic dies. Order them after the tunnel, and restart them when the tunnel recreates the interface.
- Marked Prowlarr packets need MASQUERADE out `pia`. Without it they leave with the LAN address and time out. An IPv6 REJECT on that cgroup has hung .NET indexers.
- The NixOS qBittorrent module rewrites its config on every start. A password set only in the UI is gone on the next start. Persist it through the module's restore hook, and set it with the API.
- A slow download with a fast tunnel has been a queue limit (one stalled torrent holding the slot), not the VPN.
- Lidarr's in-app updater must stay `external`. The package is a pinned tarball in the store. An in-app update cannot replace it and should not be allowed to try.

## Services worth remembering

- Netdata was removed. `modules/network/tailscale.nix` still turns off a leftover Serve route on port 19999. PIA's port-forward API also dials outbound HTTPS on 19999. That is not a local listener.
- ntfy's `base-url` cannot contain a path. A path prefix returns HTML where the client expects the API.
- An oci-container `extraOptions` of `--restart=…` conflicts with Nix's `--rm`. systemd restarts the container.
- Uptime Kuma monitors live in its sqlite database, not only in the Nix module.
- OpenLogi is installed for the MX Master 4. It was not the cause of the November pointer stutter.
- n8n is on. Editor is <http://127.0.0.1:5678>. Tailscale Serve is <https://nixos.taile9f484.ts.net:5678>. The editor base URL stays the loopback URL because Spotify OAuth rejects the tailnet host.
- Nod (`services/nod`, unit `nod-server`) is n8n Labs' agent as a trial: the upstream Compose stack on Podman's socket, 127.0.0.1:4310, tailnet HTTPS on 4310. Analytics and feedback are off (Riley's pick, Dec 5, 2026). Its secrets are `/var/lib/nod-server/secrets.env`; never print them, and keep the vault key, which encrypts Nod's stored sign-ins.
- Spark-X2.6-4B Q4_K_M with a DSpark drafter (`services/spark`, unit `llama-cpp-spark`) was the llama.cpp server on 127.0.0.1:8083, on the GTX 1660 SUPER. Riley switched it off on Dec 1, 2026 (it filled that card), with Pi, which needs it; both modules are still there.
- Liquid d1-2B (`services/d1`) was removed on Riley's ask (Dec 1, 2026); he no longer wants it. Do not bring d1 back unless he asks.
- MiniCPM-OCR (`services/minicpm-ocr`, units `minicpm-ocr` and `minicpm-ocr-parse`, `packages/llama-cpp-upstream.nix`) is on: GTX 1660 SUPER next to jarvis-voice, Q6_K, `-c 4096`, cap 1,900 MiB, floor 384 MiB, idle unload 300 s (numbers from the Dec 17 2026 by-hand test in `docs/guides/minicpm-ocr.md`). The 3050 cannot hold it beside Nemotron. Do not move it to the 3050 or raise the cap without re-measuring.
- The message router (`services/message-router`, unit `message-router`) is a SetFit classifier on the CPU, 127.0.0.1:8091: `POST /route` answers `phone` or `flint` for a message, `POST /feedback` stores a correction. Examples are in `modules/services/message-router/examples.toml` (`[train]` and held-out `[test]`). `message-router-train` retrains nightly at 04:30 and after a deploy that changes it, and swaps in a new model only if it scores at least as well on `[test]`. SetFit comes from `packages/setfit.nix`.
- Nemotron Speech Streaming (`services/nemotron-speech`) is **off since Dec 19, 2026** (Riley's pick: the Cassini app does speech-to-text on the phone with Moonshine). The module is kept and `enable = true` brings it back; apps that still stream audio get `stt_down` meanwhile. When on it is NeMo toolkit 3.0.0, float32, ~0.16 s chunks, live speech-to-text on the RTX 3050, 127.0.0.1:8089, under `packages/gpu-vram-guard.nix`: capped at 3 GiB, and it will not start or keep running if the display card runs short. Fluid Speech Pro (`services/fluid-speech`, parakeet.cpp, port 8090) is configured and off. The RTX 3050 is the display. Do not bring back the old llama.cpp servers. Pi (`apps/pi`) is the coding agent on that server. Its config is `/etc/nixos/pi`, extensions are `pi/extensions/`, sessions stay in `~/.local/state/pi/sessions`, and pi-memory notes stay in `~/.local/state/pi/memory`. Do not start a second llama.cpp.
- Jarvis's voice (`services/jarvis-voice`, unit `jarvis-voice`, log `/var/lib/jarvis-voice-tts/service.log`) is Chatterbox Turbo on the GTX 1660 SUPER, Riley's pick (Dec 1, 2026): OpenAI-style `POST /v1/audio/speech` on 127.0.0.1:8092, under `packages/gpu-vram-guard.nix` (cap 5,000 MiB). Its uv venv lives in `/var/lib/jarvis-voice-tts`; the voice is `voice.flac` in the module (Qwen3-TTS VoiceDesign male voice, seed 7103, picked Dec 17, 2026; the first clip is in git history). `.github/workflows/tts-check.yml` speaks and times a test clip. The one-off `jarvis-voice-samples` job is removed; `/var/lib/jarvis-voice-samples` (a few MB of old samples) and `/var/lib/jarvis-voice` (about 6 GB, the first deploy's venv, owned by nobody) are unused and need sudo to remove.
- SearXNG (`services/searxng`, unit `searx`) and Crawl4AI (`services/crawl4ai`, unit `podman-crawl4ai`) are the local research tools, Riley's picks (Dec 8, 2026): search, then pages to Markdown, for the overnight agent and the Cassini hub's research job. Both on 127.0.0.1 (8888, 11235) with tailnet HTTPS on the same ports. SearXNG has JSON on and no sign-in; Crawl4AI needs the token in `/var/lib/crawl4ai/env` on every call but `/health`. Keep Crawl4AI's hooks, internal URLs and insecure TLS off.
- Cassini knowledge (`services/cassini-knowledge`, units `cassini-harrier` and `cassini-reranker`) is Harrier Q8 and Qwen3-Reranker-0.6B Q8 on the CPU at 127.0.0.1:8086 and :8110, tailnet Serve on those ports, for the Cassini knowledge base (Dec 17, 2026). `packages/llama-cpp-cpu.nix`; `-ngl 0` and `CUDA_VISIBLE_DEVICES=""` so no GPU is used.
- Cassini mail sync (`services/cassini-mail`, units `cassini-mail-idle`, `cassini-mail-sync` + timer) is **off**. Account names and mailbox addresses stay in `secrets/cassini-mail-mbsyncrc.age`, `secrets/cassini-mail-imapnotify.age` and `secrets/cassini-mail-oama.age` only (Maildir under `/data/mail`, Outlook token via oama); do not put them in the repo or in docs. Outbound IMAP only; no Homepage card.
- nixctl-bridge listens on 127.0.0.1:8094 for the Discord operator. Do not publish it off loopback. Read-only nixctl runs immediately. A command saved earlier runs as saved. Anything else waits for Discord approval.
- Homepage (`services/homepage`, unit `homepage-dashboard`) is back on Riley's ask (Dec 6, 2026): 127.0.0.1:3010, tailnet HTTPS on 3010, Chrome's recommended start page. Widget keys for Immich and Jellyfin are in `/var/lib/homepage-keys/keys.env` (root-only, not git), written by `pkexec homepage-keys`. Follow the Homepage rule above.
- Comin (`core/comin`) pulls `riley1802/Nix-forge` `main` every 60s and switches. `main` only moves when CI promote is green.
- GitHub Actions runner `nix-forge` (`core/github-runner`) runs `.github/workflows/check.yml` on this desktop.
- homelab-ask-bot is a Discord DM bridge to the n8n ask-homelab webhook on loopback. Secrets are in `~/.config/homelab-ask-bot/`, not git.
- status-pages listens on loopback: node exporter `127.0.0.1:9100/metrics` and journal gateway `127.0.0.1:19531` for n8n workflows. Since Dec 7, 2026 Tailscale Serve publishes both, and Prometheus 9090 and Loki 3100, on the tailnet with no sign-in, for Homepage cards (Riley's pick). Keep the sockets on loopback.
- RustDesk direct access is tailnet TCP 21118 only (`apps/rustdesk`).
- The Rust game server (`gaming/rust-server`, unit `rust-server`) came back on Riley's ask (Dec 8, 2026), rebuilt from scratch: Carbon, native service, everything 10000x, 3000 map, 10 slots, monthly forced wipe only, tailnet only (28015/UDP, 28017/UDP, RCON 28016/TCP on `tailscale0`). SteamCMD, Carbon and the uMod plugins update on every start unless the last update was under an hour ago (`/var/lib/rust-server/updated-at`); carbon.sh runs through bash (Carbon ships it without +x); rust-server-prepare patches CraftingController (task.cancelled) and Quick Smelt (CanBeCookedByAtTemperature) for removed Rust APIs; rust-server-rates edits the configs before each start, rust-server-apply (after "Server startup complete") reloads both Carbon modules and the plugins over RCON and grants the plugin permissions, and the path unit reloads changed files live with no restart; the RCON password goes on the start line (Rust reads server.cfg after RCON setup) and LogFilterPatterns keeps it out of the journal; plugins also include SpawnHeli (/mymini, 10 s, 1000 fuel) and Backpacks (144 slots, keep on death); stacks are 500,000,000 per item that stacks in vanilla, from Stack Manager's data.json; Easy Anti-Cheat is off (+server.secure 0 +server.encryption 0 +server.eac 0) so Riley's Linux client, started as RustClient.exe, can join; 5 failed starts in 15 minutes stop the unit; `rust-server-wipe-restart.timer` restarts it on the first Thursday at 2 PM (Riley's pick). Rates are written into the configs Carbon and the plugins make themselves (`rust-server-rates`). The RCON password is `/var/lib/rust-server/rcon-password`; never print it. Guide: `docs/guides/rust-server.md`.
- Steam is `gaming/steam`. Games and Wallpaper Engine stay in `/games/steam-library` on the root disk; `~/.local/share/Steam/steamapps` points there. Do not put the library in the Nix store or on the NTFS drive at `/mnt/game-drive`. Remote Play ports stay closed.
- lidarr-drive is enabled. The 3:00 AM copy timer is installed and uses
  `~/.config/rclone/rclone.conf` (destination `gdrive:Lidarr`); it does not
  use an age secret.
## Removed on purpose

Do not bring these back unless Riley asks in this chat: GitLab, Hermes, Ghostty, Goose, the Tauri Homeport app, Netdata, World Monitor, the Raspberry Pi host, and the Pi OS / USB-bootstrap scripts. Building an aarch64 Pi image on this desktop runs under qemu and pegs every core for hours. The Pi GNOME session also boot-looped on a Pi 4.

Also removed, with their modules: Obsidian, Vault Pi (`apps/pi-vault`), Breeze TTS, the research data platform, EmbeddingGemma, Homarr, Homelable, Kokoro, the old llama.cpp servers (ports 8081, 8082, 8084, 8085, 8087, and 8088), Open Terminal, and Open WebUI. SearXNG and Crawl4AI were removed too and came back on Riley's pick (Dec 8, 2026) as new modules, `services/searxng` and `services/crawl4ai`. Spark on 8083 (`services/spark`) is the GPU llama.cpp chat server that replaced that old stack; it is off and is not Cassini knowledge. The CPU Harrier and Qwen3 reranker on 8086 and 8110 (`services/cassini-knowledge`) are separate and must not be removed as if they were the retired chat servers. Retired Serve ports are turned off by `modules/network/tailscale.nix`. Old files under `/var/lib` were left on disk. Their secret files were deleted from `secrets/` on 2026-12-04 (still in git history). `llama-api-key` stays wired to `services/spark`.

## When something breaks

1. `nixctl status`, then `nixctl logs UNIT`.
2. If it broke on the generation just applied, `nixctl rollback`.
3. The same step failing three times means stop. Report the last `ERROR:` line.
4. Add a `lessons.md` entry: what went wrong, and what resolved it.
