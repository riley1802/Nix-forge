# NixOS config

Change this computer only with `nixctl` (run `nixctl help`). Start with `nixctl map`.
Use the nixos-managing skill. Every nixctl output ends with RESULT: and usually NEXT: lines; do what NEXT says.
Never run nixos-rebuild or sudo yourself. If a task needs root, use `pkexec`.

These rules come from the chats on this machine (2026-06-29 through 2026-11-03). The service list in this file was checked against the running modules on 2026-11-10. `lessons.md` is the matching list of what went wrong and what fixed it. When a rule here and a chat disagree, the newer chat wins. When Riley says something in the moment, that wins over both.

## Before editing

1. Run `nixctl map` and read the module that owns the thing being changed. One feature lives in one file. The arr stack, including qBittorrent, lives under `modules/media/`. Jellyfin is its own module.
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
- `/etc/nixos` updates itself to `origin/main` (`nixctl-sync.timer`, and first thing in `nixctl apply` and `update`); don't `git pull` it. If `apply` says it could not update, fix what it names: a clash between a local change and a deployed one, another branch, or an unfinished merge.
- A `switch` that errors while reloading the live NTFS game drive is not a failed generation. ntfs-3g cannot remount a volume that is already mounted.
- The graphical session can block `reboot` with a logind inhibitor. The menu reboot works. From a shell, `pkexec systemctl reboot -i`.
- The agent shell often has no `python3` or `jq` on `PATH`. Use `/run/current-system/sw/bin` or a store path.
- `uv` is installed system-wide and is the default for Python projects and tools. Use `uv init`, `uv add`, `uv sync`, `uv run`, and `uv tool` instead of direct `pip`; Nix still owns system-level Python packages and services.

## This computer

- Host `nixos`, user `rileyt`, timezone `America/Chicago`. The laptop on the tailnet is `rileys-minty`, account `riley`. `ssh laptop` is that account, not `rileyt`.
- Home Manager for `rileyt` lives in `hosts/nixos/home.nix`; global wiring is `modules/system/home.nix`. It activates only on `nixctl apply`, not `home-manager switch`. Do not add Home Manager files under `modules/` except `modules/system/home.nix`. `~/.config/rclone/rclone.conf` stays unmanaged. Git name, email, and the gh alias `co` are in `hosts/nixos/home.nix`; apply links `~/.gitconfig` to that file and keeps the old one as `~/.gitconfig.backup`. Leave `~/.config/gh/hosts.yml` unmanaged. The laptop public key is `users.users.<user>.openssh.authorizedKeys.keys` in `modules/network/openssh.nix`. Do not import Cursor settings, Plasma rc files, GTK settings, OpenLogi `config.toml`, mimeapps.list, user-dirs, or rclone into Home Manager; those programs rewrite the files.
- Desktop is KDE Plasma 6 on Wayland with SDDM. KWin is pinned to the RTX 3050 with `KWIN_DRM_DEVICES=/run/display-gpu`, a symlink to `/dev/dri/by-path/pci-0000:02:00.0-card`. The by-path node itself must not be that variable: KWin splits it on `:`. Plasma (X11) is gone since Plasma 6.8 (NixOS 26.11, Dec 2026). The Cinnamon module was removed in Dec 2026. GNOME was the first desktop. There is no Pi host in this repo.
- Two NVIDIA cards, 6 GB each. The RTX 3050 drives the displays. The GTX 1660 SUPER is the second card.
- Monitors are dual 2560×1440 and can sit at 60 Hz while the panel is 144 Hz. Pointer stutter has also been a USB receiver dongle, and a burst stall when Jellyfin transcode plus the USB game drive saturated the bus. Check the dongle, refresh rates, and disk stalls before changing the compositor.
- Chrome's secure DNS stays off. With it on, Chrome asks Cloudflare and cannot resolve `nixos.taile9f484.ts.net`. MagicDNS names for `taile9f484.ts.net` go through dnsproxy to `100.100.100.100`. Tailscale's own DNS client stays off so it does not replace that forwarder.
- `*.ts.net` in Chrome is HTTPS-only. `http://nixos.taile9f484.ts.net:PORT` times out. Tailscale Serve terminates TLS. The app itself listens on `127.0.0.1`.

## Homepage rule (Riley, Dec 6 2026)

Every service on any of Riley's devices (this desktop, Minty, the Pi) that is reachable on Tailscale has a card on Homepage (https://nixos.taile9f484.ts.net:3010). A desktop service's card lives in its own module: `my.monitoring.homepage.cards.GROUP = lib.mkOrder N [ (hp.card "Name" { ... }) ];` with `hp = config.my.monitoring.homepage.link;`. `N` places it in its group (cards are 510, 520, ... in page order). Cards for things that aren't desktop modules (Minty, the Pi, GitHub) stay in the hub, `modules/monitoring/homepage.nix`. Services that are not on Tailscale stay off it. Every service that can be on Tailscale should be.

1. Adding, moving, renaming or removing a service on any device means updating its Homepage card in the same change: href (Serve HTTPS address, or the tailnet IP for plain HTTP), siteMonitor (loopback URL for desktop services), group, and the services table in `docs/guides/homepage.md`.
2. A service that could be on Tailscale but isn't: list it for Riley. Don't publish it yourself.
3. Groups stay in his order: Media, Infra, AI, GitHub, Devices. Official widgets only, no custom CSS or JS, white Material Design icons (the hub copies whichever icons the cards use), nothing loaded from outside services, no orange.

## How a service is published

- Bind the app to loopback. Open the port on `tailscale0` only. Add its route in its own module, outside its `mkIf` so a turned-off module still turns its route off: `my.network.tailscale.routes = lib.mkOrder N [ { port = PORT; on = cfg.enable; } ];` (`config = lib.mkMerge [ { route } (lib.mkIf cfg.enable { ... }) ];`). The one Tailscale Serve unit in `modules/network/tailscale.nix` writes them all; a second unit that also writes Serve config races it and drops routes at boot. A deleted module's port goes into the hub's `retiredPortsExplicit`.
- `openFirewall = true` opens the home LAN. That is a separate decision. SSH is tailnet-only.
- Containers run on Podman. Publish every port as `127.0.0.1:HOST:CONTAINER`. Podman's port rules skip the NixOS firewall, so a port published on every address is on the LAN even when the firewall looks closed; `modules/system/podman.nix` fails the build for any other form.
- Accounts for Immich live under `/var/lib/…`. Nix does not own those databases. Edit them with the app's own UI or its database, with the service stopped when the file is sqlite.
- After an agenix edit, the running service still has the old `/run/agenix` file until `nixctl apply`. A restart alone does not re-decrypt.
- Edit secrets with `agenix` from `/etc/nixos` and `AGENIX_RULES=secrets/secrets.nix`. A non-interactive `EDITOR=cp` can encrypt an empty file. Encrypted `.age` files are tracked. `secrets/result` is a build symlink and stays untracked. Never print plaintext, tokens, or password hashes.

## Disks

- `/vault` is the ext4 disk labeled vault. Its mount parent stays `root:root`. systemd tmpfiles refuse to create directories there otherwise ("unsafe path transition"). `/vault/media` is a bindfs view of the game drive, group `media`, mode `0770`. `mirror-only=@media` left the group as `users` and Sonarr and Lidarr could not see the download folders.
- `/data` is the Samsung 256 GB NVMe (UUID `b4205a07-a02d-4812-90bc-827d72a56683`), owned by rileyt. Nothing uses it: Cassini's folders there were deleted in Dec 2026 (`docs/guides/cassini-removed.md`). The 8 GB swap on the same disk stays unused.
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
- Phone alerts for a service (ntfy `uptime`): add its address in its own module with `my.monitoring.whats-running.checks.NAME = { url = "http://127.0.0.1:PORT/..."; unit = "NAME.service"; };` (monitoring/whats-running). Uptime Kuma, Grafana, Prometheus, Loki, Fluent Bit and Portainer were removed in the Dec 2026 cleanup.
- OpenLogi is installed for the MX Master 4. It was not the cause of the November pointer stutter.
- n8n is on. Editor is <http://127.0.0.1:5678>. Tailscale Serve is <https://nixos.taile9f484.ts.net:5678>. The editor base URL stays the loopback URL because Spotify OAuth rejects the tailnet host.
- Liquid d1-2B (`services/d1`) was removed on Riley's ask (Dec 1, 2026); he no longer wants it. Do not bring d1 back unless he asks.
- Qwen4 (`agents/qwen4-3050`, `agents/qwen4-1660`, shared part `agents/qwen4`) is Riley's pick (Dec 29, 2026): two PolyStrata servers, one per NVIDIA card, 256K of context on the 3050 (8090) and 128K on the 1660 SUPER (8091), 127.0.0.1 with tailnet HTTPS on the same ports. The model loads on the first request and unloads after 30 minutes without one on the 3050 (Riley's pick), 2 minutes on the 1660 (`idleUnload`, per card). Don't raise both to 512K: it left 2.6 GB of RAM. Logs are in `/var/log/qwen4`, not the journal, which is open on the tailnet. The key is `secrets/cassini-hub-polystrata.age`. Engine bumps need a test on both cards. Guide: `docs/guides/qwen4-desktop.md`.
- Home Assistant (`apps/home-assistant`, unit `home-assistant`) is Riley's ask (Dec 31, 2026), for the Echo Dot on TECHO5. Native module, plain HTTP on 8123 on `tailscale0` and on the home network for `lanSubnet` only (IPv4): the Dot fetches its spoken replies from there. mDNS (5353/UDP) is open to the same subnet. Don't add an `http:` block: since 2026.8 it's tried once and dropped after 5 minutes, so Tailscale Serve (which needs `trusted_proxies`) doesn't fit. Don't put location, name, units or time zone in Nix: the repo is public and it locks them on the page. An integration's page name goes in `extraComponents` before it can be added. `google_translate` is left out on purpose (replies would go to Google). Speech is `apps/voice`, below. Desktop Bluetooth (BlueZ, stock settings) is on for it since Dec 31, 2026, for SwitchBot; before that nothing here used Bluetooth. SwitchBot's token and secret are typed on the page only. Its repair notice about orjson is a false alarm here: nixpkgs' package loads meteorjson instead. State is `/var/lib/hass`. Guide: `docs/guides/home-assistant.md`.
- Voice assistant (`apps/voice`) is Riley's pick (Dec 31, 2026), a test set for the Echo Dot: Moonshine (`moonshine`, 10300) hears, the 3050's Qwen4 answers through `qwen4-bridge` (8092), Piper (`wyoming-piper-ryan`, 10200) talks. All on 127.0.0.1 only, since none has a sign-in; speech runs on the processor, never a graphics card. The bridge adds `reasoning_effort: none` and the key, so Qwen4's own config stays as it is for everyone else. `modules/apps/voice/home_assistant` connects the three to Home Assistant once and never touches a choice made on its page. Don't log what is said: the journal is open on the tailnet. The model and the voice are pinned by hash in `packages/`. `checks/voice.nix` tests it all with real speech. Guide: `docs/guides/voice.md`.
- No other speech server or model server runs on the desktop. The RTX 3050 is the display. Do not bring back the old llama.cpp servers.
- SearXNG (`agents/searxng`, unit `searx`) and Crawl4AI (`agents/crawl4ai`, unit `podman-crawl4ai`) are the local research tools, Riley's picks (Dec 8, 2026): search, then pages to Markdown, for agents. Both on 127.0.0.1 (8888, 11235) with tailnet HTTPS on the same ports. SearXNG has JSON on and no sign-in; Crawl4AI needs the token in `/var/lib/crawl4ai/env` on every call but `/health`. Keep Crawl4AI's hooks, internal URLs and insecure TLS off.
- T3 Code (`agents/t3code`, user unit `t3code`, `systemctl --user`) is Riley's pick (Dec 23, 2026): the agents control plane for his phone and voice, with Qwen4 on PolyStrata through OpenCode (`pkgs.t3code` and `pkgs.opencode` from the unstable pin). 127.0.0.1:3773, tailnet HTTPS on 3773 through the Serve hub; do not use `t3 serve --tailscale-serve` (a second writer of Serve config). Data in `~/.t3-service`. OpenCode is limited to the `polystrata` provider, so T3's text generation can't fall back to the public `opencode/big-pickle`. New threads start in Auto-accept edits (Riley's pick). Telemetry Off and provider update checks off. stdout goes to null because `t3 serve` prints a one-time pairing token there and the journal gateway is open on the tailnet. The key is `secrets/cassini-hub-polystrata.age` through agenix. Pair a device with `t3code-pair`. No model calls to Minty while a game runs there; nothing in T3 Code or OpenCode calls Qwen4 on its own. Guide: `docs/guides/t3code.md`.
- Homepage (`monitoring/homepage`, unit `homepage-dashboard`) is back on Riley's ask (Dec 6, 2026): 127.0.0.1:3010, tailnet HTTPS on 3010, Chrome's recommended start page. Widget keys for Immich and Jellyfin are in `/var/lib/homepage-keys/keys.env` (root-only, not git), written by `pkexec homepage-keys`. Follow the Homepage rule above.
- Comin (`system/comin`) pulls `riley1802/Nix-forge` `main` every 60s and switches. `main` only moves when CI promote is green.
- GitHub Actions runner `nix-forge` (`dev/github-runner`) runs `.github/workflows/check.yml` on this desktop.
- status-pages listens on loopback: node exporter `127.0.0.1:9100/metrics` and journal gateway `127.0.0.1:19531` for n8n workflows. Since Dec 7, 2026 Tailscale Serve publishes both on the tailnet with no sign-in, for Homepage cards (Riley's pick). Keep the sockets on loopback.
- RustDesk direct access is tailnet TCP 21118 only (`desktop/rustdesk`).
- The Rust game server (`gaming/rust-server`, unit `rust-server`) runs only while Rust is open on Minty (Riley's pick, Dec 28, 2026): off is normal, don't start it or give it a `wantedBy`. `minty/rust-server-watch` touches `/run/rust-server-minty/open` over SSH; `rust-server-minty.service` starts the server and stops it 2 minutes after the last touch, whoever started it and whoever is on. It came back on his ask (Dec 8, 2026), rebuilt from scratch: Carbon, native service, everything 10000x, 3000 map, 10 slots, monthly forced wipe only, tailnet only (28015/UDP, 28017/UDP, RCON 28016/TCP on `tailscale0`). SteamCMD, Carbon and the uMod plugins update on every start unless the last update was under an hour ago (`/var/lib/rust-server/updated-at`); carbon.sh runs through bash (Carbon ships it without +x); rust-server-prepare patches CraftingController (task.cancelled) and Quick Smelt (CanBeCookedByAtTemperature) for removed Rust APIs; rust-server-rates edits the configs before each start, rust-server-apply (after "Server startup complete") reloads both Carbon modules and the plugins over RCON and grants the plugin permissions, and the path unit reloads changed files live with no restart; the RCON password goes on the start line (Rust reads server.cfg after RCON setup) and LogFilterPatterns keeps it out of the journal; plugins also include SpawnHeli (/mymini, 10 s, 1000 fuel) and Backpacks (144 slots, keep on death); stacks are 500,000,000 per item that stacks in vanilla, from Stack Manager's data.json; Easy Anti-Cheat is off (+server.secure 0 +server.encryption 0 +server.eac 0) so Riley's Linux client, started as RustClient.exe, can join; 5 failed starts in 15 minutes stop the unit; `rust-server-wipe-restart.timer` restarts it on the first Thursday at 2 PM (Riley's pick). Rates are written into the configs Carbon and the plugins make themselves (`rust-server-rates`). The RCON password is `/var/lib/rust-server/rcon-password`; never print it. Guide: `docs/guides/rust-server.md`.
- App controls (`system/app-controls`) is a polkit rule, Riley's yes (Dec 24, 2026): `rileyt` may start, stop and restart a fixed list of app services with no password, for the app cards on Minty. Plain `systemctl`, not `pkexec`. It is there for Riley's buttons: it is not permission for an agent to stop or restart an app without being asked. Adding a unit is its own PR. Guide: `docs/guides/app-controls.md`.
- Cassini was removed on Riley's ask (Dec 22, 2026): the hub, its voice, message router, MiniCPM-OCR, Harrier embeddings, Qwen3 re-ranker, `/data` layout, signing key, release runner and passkey file, and the password-free `agents/agent-access` rule, which listed only Cassini's units. Do not bring any of it back unless he asks. Its data was deleted too, except `~/cassini-my-messages.jsonl`: his own messages, private, never to go into a repo, a log or a chat. Details: `docs/guides/cassini-removed.md`.
- There is no off-site backup. Vaultwarden, Immich, the databases and `/data` exist on this desktop only; the nightly Vaultwarden and n8n copies are on the same machine. Riley plans to rebuild a backup later (Dec 21, 2026).
- lidarr-drive is enabled. The 3:00 AM copy timer is installed and uses
  `~/.config/rclone/rclone.conf` (destination `gdrive:Lidarr`); it does not
  use an age secret.
## Removed on purpose

Do not bring these back unless Riley asks in this chat: GitLab, Hermes, Ghostty, Goose, the Tauri Homeport app, Netdata, World Monitor, the Raspberry Pi host, and the Pi OS / USB-bootstrap scripts. Building an aarch64 Pi image on this desktop runs under qemu and pegs every core for hours. The Pi GNOME session also boot-looped on a Pi 4.

Also removed, with their modules: Obsidian, Vault Pi (`apps/pi-vault`), Breeze TTS, the research data platform, EmbeddingGemma, Homarr, Homelable, Kokoro, the old llama.cpp servers (ports 8081, 8082, 8084, 8085, 8087, and 8088), Open Terminal, and Open WebUI. SearXNG and Crawl4AI were removed too and came back on Riley's pick (Dec 8, 2026) as new modules, `agents/searxng` and `agents/crawl4ai`. Retired Serve ports are turned off by `modules/network/tailscale.nix`. Old files under `/var/lib` were left on disk; restructure stage 5 (Dec 2026) deleted the ones of Homarr, Homelable, Netdata, Open Terminal, Docker, the research data platform and the LightDM login screen, plus `~/.cache/uv`, `~/.cache/pip` and the spare Postgres database `information` (its role stays). Their secret files were deleted from `secrets/` on 2026-12-04 (still in git history).

Removed on Riley's ask (Dec 21, 2026), with their modules, guides and Homepage cards: Steam, the AV1 trial and AV1 loop, Gemini CLI, OpenHands (day and night copies, and with them the overnight agent's desktop half), Nod, Spark, the Pi coding agent, Fluid Speech, Nemotron Speech, Cassini mail sync, and the restic backup. All of it is in git history up to `86d829d`. The Rust game server does not need Steam. Files under `/var/lib`, Podman volumes and `/games/steam-library` were left on disk.
Removed in the Dec 2026 cleanup (restructure stage 1), with their modules, guides, Tailscale routes and Homepage cards: Uptime Kuma (its phone alerts moved to What's running), Grafana and its dashboards, the Prometheus server, Loki, Fluent Bit, Portainer, homelab-ask-bot, nixctl-bridge, the desktop's Qwen Code (Minty's stays), the Cinnamon module, KDE Discover, and the Orca screen reader with speech-dispatcher. The node exporter, the journal gateway and Podman stay.

## When something breaks

1. `nixctl status`, then `nixctl logs UNIT`.
2. If it broke on the generation just applied, `nixctl rollback`.
3. The same step failing three times means stop. Report the last `ERROR:` line.
4. Add a `lessons.md` entry: what went wrong, and what resolved it.
