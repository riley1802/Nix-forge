# NixOS Desktop Configuration

This repository is the NixOS configuration for the `nixos` workstation. It
defines a KDE Plasma desktop, dual-NVIDIA graphics, OpenSSH over the tailnet,
ntfy, n8n, Immich, Uptime Kuma, and a torrent media stack.
qBittorrent and Prowlarr lookups use a Private Internet Access WireGuard tunnel. The
rest of the desktop stays on the home network.

How to use, restart and check every service on the desktop, Minty, the Pi and the
phone: [docs/master-user-guide.md](docs/master-user-guide.md).

## Repository layout

```nix
flake.nix                         inputs and one host
flake.lock                        exact input revisions
dev/flake.nix                     global dev shell, separate from the system flake
dev/flake.lock                    nixpkgs pin for that shell only
hosts/nixos/default.nix           hostname, shared settings, which modules are on
hosts/nixos/packages.nix          programs installed by name
hosts/nixos/home.nix              Home Manager config for the login user
hosts/nixos/hardware-configuration.nix
modules/core/                     nix, boot, system, settings, users, nixctl, overlays
modules/core/comin.nix            Git pull of main and switch (Comin)
modules/core/github-runner.nix    self-hosted GitHub Actions runner (nix-forge)
modules/services/ledger-rush-release/  second runner (Ledger-rush): signs and publishes release APKs
modules/core/home.nix             Home Manager NixOS module (useGlobalPkgs, backups)
modules/dev/shell.nix             interactive `nix dev` command
modules/dev/android-testing.nix   Android SDK, emulator, Studio, Maestro + mobile-mcp for the coding agents
modules/dev/claude-remote.nix     always-on Claude Code Remote Control, so Claude chats can work here
modules/infra/                    Prometheus, Grafana, Loki, Fluent Bit (more infra services move here)
modules/hardware/                 NVIDIA driver, vault disk, data disk, game drive
modules/desktop/                  Plasma, Cinnamon (off), KDE Connect, Chrome DNS policy
modules/network/                  Tailscale, DNS, SSH, NetworkManager, PIA, firewall
modules/services/arr/             Sonarr, Radarr, Lidarr, Bazarr, Prowlarr, Seerr,
                                  qBittorrent, Cleanuparr, Jellyfin, lidarr-drive,
                                  the AV1 trial (whole-movie encode and QuickSync
                                  check), and the shared media directories
modules/services/                 Immich, n8n, ntfy, Uptime Kuma, Podman, Spark,
                                  nixctl-bridge, homelab-ask-bot, status-pages,
                                  nemotron-speech, fluid-speech, minicpm-ocr,
                                  message-router, jarvis-voice
modules/services/homelab-ask-bot.nix
modules/services/status-pages.nix
modules/apps/                     openlogi.nix, rustdesk.nix, pi.nix
pi/                               Pi agent config (models, settings, skills, extensions)
agent-skills/                     skills for Riley's local agents (Nod, coding agent);
                                  not loaded anywhere yet
packages/                         Lidarr build, llama-cpp, agy, homelab-ask-bot, setfit,
                                  parakeet-cpp, gpu-vram-guard,
                                  llama-cpp-upstream
packages/agy.nix
packages/homelab-ask-bot/
.github/workflows/check.yml       lint, build, promote on the nix-forge runner
tools/nixctl.sh                   the nixctl command
AGENTS.md                         short nixctl loader for agents
nix-agent.md                      machine rules for agents
modules/default.nix               auto-imports every .nix file under modules/
agent.md                          Cursor pointer to the agent docs
docs/master-user-guide.md         one section per service, links to docs/guides/
secrets/                          agenix recipients and encrypted files
pia/                              public PIA certificate and server list
```

`modules/default.nix` imports every `.nix` file under `modules/`. A new
module is just a new file there; nothing else lists it by hand.

`hosts/nixos/default.nix` is the control panel. Feature settings stay in the
module that owns them. `hosts/nixos/hardware-configuration.nix` is generated
by `nixos-generate-config` and should not be edited by hand.

- `flake.nix` pins NixOS to the `nixos-26.05` branch. Cursor, Radarr, Sonarr,
  Immich, and `rustdesk-flutter` come from `nixpkgs-unstable`. Cursor, Radarr,
  and Sonarr are there because 26.05 lags behind. Immich is 3.3.5 on that pin
  because 26.05 has 2.7.5, which is marked insecure, and phone apps need 3.x.
  The overlays live in `modules/core/overlays.nix`.
- `packages/lidarr.nix` is the official Lidarr 3.1.6.5079 release, because
  nixpkgs does not have it yet.
- `modules/services/uptime-kuma.nix` enables the stock NixOS module
  (`services.uptime-kuma`) with the nixpkgs package. Port 3001 is opened
  on `tailscale0` and Tailscale Serve exposes HTTPS on the tailnet, same
  pattern as Immich and ntfy.
- `modules/services/arr/cleanuparr.nix` builds the official Cleanuparr
  2.10.12 linux-amd64 release and runs it. nixpkgs does not have it.
- `modules/services/ntfy.nix` runs ntfy 2.26.0 from the nixos-26.05 module
  and publishes it with Tailscale Serve. The phone password and the
  publisher token are age secrets. `secrets/ntfy-auth.age` is what the
  server reads. `secrets/ntfy-passwords.age` is the copy for the phone app.
- `modules/services/immich.nix` runs Immich 3.3.5 from nixpkgs-unstable
  because 26.05 has 2.7.5. The nixos-26.05 `services.immich` module still
  provides PostgreSQL, Redis, pgvector, and VectorChord. Photos are stored
  in `/vault/immich`.
- Netdata was removed. `modules/network/tailscale.nix` still turns off a
  leftover Serve route on port 19999. PIA's port-forward API also uses
  outbound HTTPS to port 19999. That is not a local listener. The same
  unit turns off retired Serve ports: 19999 (Netdata),
  7575 (homarr), 8081, 8082, 8084, 8085, 8087, and 8088.
  Port 8083 is Spark-X2.6-4B when `my.services.spark.enable` is true.
  Active Serve ports are 2283 Immich, 5678 n8n, 2586 ntfy, 3001 Uptime
  Kuma, 8083 Spark, 11011 Cleanuparr, 3000 Grafana, and 3010 Homepage.
- Jellyfin, lidarr-drive, and the other arr apps live in
  `modules/services/arr/`. With `lidarr-drive` enabled, the nightly copy
  timer is installed and uses the desktop user's rclone config at
  `~/.config/rclone/rclone.conf` (destination `gdrive:Lidarr`), not an
  agenix secret.
- `modules/network/pia.nix` builds the split tunnel and routes Prowlarr
  lookups through it.
- `secrets/secrets.nix` lists the age recipients. `secrets/pia-credentials.age`
  is the encrypted PIA username and password. The decrypted file is
  `/run/agenix/pia-credentials` and is not in git. `secrets/ntfy-auth.age`
  and `secrets/ntfy-passwords.age` are the ntfy credentials. Decrypted
  copies are `/run/agenix/ntfy-auth` and `/run/agenix/ntfy-passwords`.
  `secrets/llama-api-key.age` is the Spark / llama.cpp API key; the decrypted copy is
  `/run/agenix/llama-api-key` (mode `0440`, group `users`, so the desktop
  user can call the API from Pi).
  `secrets/cassini-keystore.age` and `secrets/cassini-keystore-password.age`
  are the Cassini app's signing key and its password, decrypted root-only
  (`0400`) to `/run/agenix/`. Every release of the app must be signed with
  this key. `cassini-signing-key-check` checks at boot that it opens and
  matches `modules/services/cassini-signing-key/cert.pem`.
- `secrets/ledger-rush-keystore.age` and
  `secrets/ledger-rush-keystore-password.age` are the Ledger Rush game's
  signing key and its password, decrypted to `/run/agenix/` (`0440`, readable
  only by root and the `ledger-rush-runner` group). Every release of the game
  must be signed with this key.
  `ledger-rush-signing-key-check` checks at boot that it opens and matches
  `modules/services/ledger-rush-signing-key/cert.pem`.
- `pia/ca.rsa.4096.crt` and `pia/pia-servers.json` are public PIA material
  used to reach a server by IP when the VPN hostnames are filtered.

## System configuration

The workstation uses:

- systemd-boot on EFI
- hostname `nixos`
- NetworkManager
- timezone `America/Chicago` and locale `en_US.UTF-8`
- Nix flakes and the `nix-command` interface
- unfree packages and redistributable firmware
- the proprietary stable NVIDIA driver with modesetting
- two NVIDIA GPUs, 6 GiB each. The RTX 3050 is the display card. The GTX
  1660 SUPER runs Jarvis's voice (Chatterbox Turbo); Spark is off and d1-2B
  removed, both Dec 1, 2026.
- KDE Plasma 6 on Wayland with SDDM. KWin is pinned to the RTX 3050 through
  `/run/display-gpu`, because `KWIN_DRM_DEVICES` is split on `:` and the PCI
  path contains colons. Plasma (X11) stays in the SDDM menu. Cinnamon remains
  in `modules/desktop/cinnamon.nix` and is off; turn it on only with Plasma
  off, because each desktop starts its own display manager.
- PipeWire for ALSA and PulseAudio clients
- KDE Connect
- Tailscale with manual login and no automatically provisioned auth key
- Podman, the container engine, with its Docker-compatible socket on
  `/run/docker.sock` for tools that expect Docker. Podman's port rules bypass
  the NixOS firewall, so every OCI container in Nix-forge must publish its
  ports on `127.0.0.1`; the build fails otherwise.
- a local DNS proxy on `127.0.0.1:53` that forwards lookups over TLS.
  Names under `taile9f484.ts.net` go to MagicDNS at `100.100.100.100`
  instead, because 1.1.1.1 does not know them. Tailscale's own DNS client
  stays off so it does not replace this forwarder.
- a managed Chrome policy that turns Chrome's "secure DNS" off, so Chrome
  uses that forwarder. With secure DNS left on Cloudflare, Chrome cannot
  resolve `nixos.taile9f484.ts.net`.

The normal user is `rileyt`, with membership in `wheel`, `networkmanager`,
`podman`, and `media`. Git's name and email, the gh alias `co`, and the laptop SSH public key are declared in the config (`home.nix` and `modules/network/openssh.nix`). Podman group membership is effectively root-equivalent
and should only be granted to trusted users.

Cursor (`code-cursor`), Discord, GitHub CLI (`gh`), Git, Google Chrome,
htop, Spotify, uv, `agy` (Google Antigravity CLI, pinned in `packages/agy.nix`), and `nodejs` are
installed system-wide from `hosts/nixos/packages.nix`. OpenLogi comes from `modules/apps/openlogi.nix`
and is the local manager for the MX Master 4; its agent starts with the
graphical session. RustDesk is `rustdesk-flutter` from the unstable overlay,
installed by `modules/apps/rustdesk.nix`, because nixos-26.05 `rustdesk` is
the old Sciter client. Pi (`pi-coding-agent` 1.4.0 from the unstable overlay)
is installed by `modules/apps/pi.nix`. Its config is `pi/` in this repo, and
the `pi` command points at that directory from any working directory. It
talks to Spark on loopback and must not start its own llama.cpp. The `uinput` kernel module is loaded at boot so
OpenLogi's device node receives a seat ACL. The menu also has a Chrome app
entry for Cleanuparr that opens `http://127.0.0.1:11011`.

For Python development, uv is the default project and package manager:
use `uv init`, `uv add`, `uv sync`, `uv run`, and `uv tool` rather than
calling `pip` directly. Nix remains responsible for system-level Python
packages and service environments.

The NixOS firewall stays enabled.

- KDE Connect uses TCP and UDP 1714–1764 on `enp132s0` only, so a phone on
  the home Wi-Fi can pair. Those ports are not accepted on Tailscale or on
  the VPN.
- OpenSSH accepts TCP port 22 only on `tailscale0`, and only for `rileyt`,
  using public keys. Password and root logins are disabled.
- Jellyfin accepts TCP port 8096 on `enp132s0` and `tailscale0` on
  purpose, so a phone or another player on the home Wi-Fi can use
  `http://192.168.50.101:8096`, and any device on the tailnet can play
  video and music. That port is not accepted on the VPN interface.
- What's running accepts TCP port 8098 on `tailscale0` only; it listens on
  `127.0.0.1:8098` and Tailscale Serve presents it (a read-only page, see
  `docs/guides/whats-running.md`).
- Uptime Kuma accepts TCP port 3001 on `tailscale0` only. The process listens
  on `127.0.0.1:3001`. Tailscale Serve presents HTTPS for
  `nixos.taile9f484.ts.net:3001` and proxies to that port. This computer can
  still open `http://127.0.0.1:3001`. The home network and the VPN cannot.
- ntfy accepts TCP port 2586 on `tailscale0` only. The process listens on
  `127.0.0.1`. Tailscale Serve presents HTTPS for
  `nixos.taile9f484.ts.net:2586` and proxies to that port. This computer
  can still open `http://127.0.0.1:2586`. The home network and the VPN
  cannot.
- Immich accepts TCP 2283 on `tailscale0` only. The process listens on
  `127.0.0.1`. Tailscale Serve presents HTTPS for
  `nixos.taile9f484.ts.net:2283` and proxies to that port. This computer
  uses `http://127.0.0.1:2283`. The home network and the VPN cannot.
- Cleanuparr accepts TCP port 11011 on `tailscale0` only. The process
  listens on `127.0.0.1`. Tailscale Serve presents HTTPS for
  `nixos.taile9f484.ts.net:11011` and proxies to that port. This computer
  can still open `http://127.0.0.1:11011`. The home network and the VPN
  cannot.
- Grafana accepts TCP port 3000 on `tailscale0` only. The process listens on
  `127.0.0.1:3000`. Tailscale Serve presents HTTPS for
  `nixos.taile9f484.ts.net:3000`. Prometheus (`127.0.0.1:9090`) is its data
  source. The first sign-in is admin/admin; change it at once. The secret key
  is `secrets/grafana-secret-key.age`. The Node Exporter Full dashboard is a
  pinned, read-only file in `modules/infra/grafana-dashboards/`.
- Prometheus (`127.0.0.1:9090`) and Loki (`127.0.0.1:3100`) are also on
  Tailscale Serve since Dec 7, 2026 (`nixos.taile9f484.ts.net:9090` and
  `:3100`, no sign-in), for their Homepage cards.
- Loki listens on `127.0.0.1:3100` and keeps one year of logs under
  `/var/lib/loki`. Fluent Bit reads the systemd journal, Podman containers
  included, and sends it there. Grafana has Loki as a data source: Explore,
  then Loki, then a query such as `{unit="grafana.service"}`. Labels are
  `job`, `host`, `unit`, `identifier` and `priority`. Lines from Nov 26 23:07 to
  Dec 2 08:00 UTC were loaded once on Dec 2 and carry `backfill="true"`.
- n8n accepts TCP port 5678 on `tailscale0` only. The process listens on
  `127.0.0.1:5678`. Tailscale Serve presents HTTPS for
  `nixos.taile9f484.ts.net:5678`. This computer uses
  `http://127.0.0.1:5678`. The editor base URL is that loopback address
  because Spotify OAuth allows plain HTTP only for `127.0.0.1` and rejects
  the tailnet host.
- Spark-X2.6-4B accepts TCP port 8083 on `tailscale0` only. `llama-server`
  listens on `127.0.0.1:8083`. Tailscale Serve presents HTTPS for
  `nixos.taile9f484.ts.net:8083`. The API key is the age secret
  `secrets/llama-api-key.age` (decrypted at `/run/agenix/llama-api-key`).
- RustDesk accepts TCP port 21118 on `tailscale0` only, for Android direct
  access. That port is not on the LAN or the VPN.
- nixctl-bridge listens on `127.0.0.1:8094` only. It is not on Tailscale.
  Read-only `nixctl` commands run immediately. A command saved earlier runs
  as saved. Anything else waits for Discord approval. Do not publish this
  port.
- The media web pages and the qBittorrent WebUI accept their ports on
  `tailscale0` only: 5055 Seerr, 6767 Bazarr, 7878 Radarr, 8080
  qBittorrent, 8686 Lidarr, 8989 Sonarr, and 9696 Prowlarr. These are
  admin pages. This repository does not contain a Tailscale ACL or
  policy file, so tailnet membership is the network limit, and each
  app still requires its own login. Those passwords are not in git.
  KDE Connect stays on the home network, and the torrent listen port
  stays on the VPN.
- qBittorrent's torrent port is accepted only on the `pia` interface.

The system SSH client maps `ssh laptop` to
`riley@rileys-minty.taile9f484.ts.net`.

`system.stateVersion` is `26.05`. Do not change it during a normal NixOS
upgrade; it controls compatibility defaults for stateful services.

## Media stack

Requests and playback work in a browser on this computer. The same pages
are available on the tailnet. Only Jellyfin is also open on the home Wi-Fi.

| App | Address | Role |
| --- | --- | --- |
| Seerr | <http://127.0.0.1:5055> or <http://nixos.taile9f484.ts.net:5055> | Request a show or movie |
| Jellyfin | <http://192.168.50.101:8096> on Wi-Fi, <http://nixos.taile9f484.ts.net:8096> on Tailscale | Watch and listen |
| Sonarr | <http://127.0.0.1:8989> or <http://nixos.taile9f484.ts.net:8989> | TV downloads and library |
| Radarr | <http://127.0.0.1:7878> or <http://nixos.taile9f484.ts.net:7878> | Movie downloads and library |
| Prowlarr | <http://127.0.0.1:9696> or <http://nixos.taile9f484.ts.net:9696> | Indexers for the apps above |
| Lidarr | <http://127.0.0.1:8686> or <http://nixos.taile9f484.ts.net:8686> | Music. Add artists here; Seerr does not request music |
| Bazarr | <http://127.0.0.1:6767> or <http://nixos.taile9f484.ts.net:6767> | Subtitles, after a language profile is chosen |
| qBittorrent | <http://127.0.0.1:8080> or <http://nixos.taile9f484.ts.net:8080> | Torrent client. Sonarr, Radarr, and Lidarr drive it |
| Cleanuparr | <http://127.0.0.1:11011> or <https://nixos.taile9f484.ts.net:11011> | Removes stalled, failed, and blocked downloads. The first visit creates the login. Cleaners stay off until enabled. Turn Dry run on first |
| Uptime Kuma | <http://127.0.0.1:3001> or <https://nixos.taile9f484.ts.net:3001> | Whether the apps above, Pi-hole, and the tailnet path to the Pi are up |

A request in Seerr goes to Sonarr or Radarr. That app asks Prowlarr for a
torrent. Prowlarr's search leaves through the VPN. The grab goes to
qBittorrent, which is bound to the `pia` interface, so the download stops if
the tunnel is down instead of using the home address. Finished files are
moved into the library and then show up in Jellyfin. Cleanuparr reads the
same queue. Its login and the API keys it stores stay in
`/var/lib/cleanuparr`. Turn on Dry run in its General page before enabling
a cleaner, or the cleaner deletes downloads.

The vault disk is mounted at `/vault`. `/vault/media` is a bindfs view of
the game drive. Files there show as group `media`, mode `0770`, so Sonarr,
Radarr, Lidarr, and the other media apps can read and write them. The NTFS
volume underneath stays rileyt-only, which is what keeps `old stuff` private.

- Incomplete downloads: `/vault/media/downloads/incomplete`
- TV, movies, and music downloads: `/vault/media/downloads/tv`, `movies`, and `music`
- Library: `/vault/media/library/tv`, `movies`, and `music`

Sonarr, Radarr, Lidarr, Bazarr, and Jellyfin run as group `media`. Sonarr's
config directory and qBittorrent's config directory are mode `0700` so other
local accounts cannot read API keys or the WebUI password hash. PIA
credentials stay in the age file. Do not commit plaintext passwords, API
keys, or WireGuard private keys.

Uptime Kuma checks those apps every 60 seconds, plus Pi-hole on the home
network and the same Pi-hole page over its tailnet address. The second
check fails when Tailscale cannot reach the Pi even if the home-network
check is still up. The admin account, monitor list, and the ntfy
notification live under `/var/lib/uptime-kuma/` (e.g. `kuma.db`). That directory is not in git.
Stop the service before editing the sqlite file.
The notification posts to this computer's ntfy topic `uptime` and is
attached to every monitor.
The dashboard is HTTP inside the Tailscale tunnel, which is already
encrypted. It is not published on the home LAN.

## Cassini mail sync (`services/cassini-mail`)

**Off** on this host (`my.services.cassini-mail.enable = false`). When enabled,
`mbsync` (isync with the XOAUTH2 plugin) and `goimapnotify` pull IMAP into a
Maildir under `/data/mail`, using three agenix secrets
(`cassini-mail-mbsyncrc.age`, `cassini-mail-imapnotify.age`,
`cassini-mail-oama.age`). `oama` fetches the Outlook OAuth2 token. Riley
creates the secrets with `agenix` and does the one-time sign-in by hand.
Outbound IMAP only — not on Tailscale and not on Homepage.
Guide: `docs/guides/cassini-mail.md`.

## ntfy

ntfy is the push server for the phone. On this computer the web app is
`http://127.0.0.1:2586`. On the tailnet it is
`https://nixos.taile9f484.ts.net:2586`. The phone has to be on the same
tailnet. Install Tailscale on the phone and log in before subscribing.

Anonymous publish and subscribe are denied, and signup is off. Two users
are created at startup. The plaintext is not in git. Read it with:

```sh
pkexec cat /run/agenix/ntfy-passwords
```

| Who | User | Can |
| --- | --- | --- |
| Phone | `rileyt` | Read and publish every topic |
| Sonarr, Radarr, Lidarr, Uptime Kuma | `apps` | Publish only, using the token |

| Topic | Who publishes | When |
| --- | --- | --- |
| `movies` | Radarr | A movie file is imported |
| `shows` | Sonarr | An episode file is imported |
| `music` | Lidarr | A release is imported |
| `uptime` | Uptime Kuma | A monitor changes state |
| `backup` | The nightly backup | A run fails (a good night sends nothing) |

A grab, which is the moment a torrent is added, does not notify. An
upgrade to a better copy does not notify either. Those switches are in
each app under Settings, Connect, on the ntfy connection. The connections
are stored in each app's database, not in this repository.

Messages are kept for 24 hours, including across a reboot, so a phone that
was off overnight still receives them.

On the phone:

1. Install the ntfy app.
2. Set the default server to `https://nixos.taile9f484.ts.net:2586` with
   no trailing slash. The iOS app only wakes for a server URL that matches
   this exactly.
3. Log in as `rileyt` with the phone password from the file above.
4. Subscribe to `movies`, `shows`, `music`, and `uptime`.

Android keeps its own connection to this server. Turn off battery
optimization for ntfy, or the phone will stop showing notifications after
it sleeps. iOS cannot keep that connection. This server asks `ntfy.sh` to
wake the phone. The wake-up text is `New message` and does not include the
movie, show, or song title. The phone then downloads the real message from
this computer. If the phone is not on the tailnet, the lock screen stays
on `New message`.

## Immich

Immich is the photo and video backup server. On this computer it is
`http://127.0.0.1:2283`. On the tailnet it is
`https://nixos.taile9f484.ts.net:2283`. The phone app uses the tailnet
URL. The process listens on `127.0.0.1`, and Tailscale Serve presents
HTTPS for that hostname.

The library is `/vault/immich`, mode `0700`, owned by user `immich` and
group `immich`. The Postgres database stays on the root disk at the
module default. Redis is a local unix socket. The server is Immich
3.3.5 from the nixpkgs-unstable pin. nixos-26.05 packages 2.7.5, which
is marked insecure.

The first visit creates the admin account. Do that on this computer at
`http://127.0.0.1:2283`, before an untrusted device is on the tailnet,
and leave open registration disabled.

Machine learning for faces and search runs on CPU. The module default
is one worker. The RTX 3050 is left to the desktop. The GTX 1660 SUPER
runs Jarvis's voice.

On the phone:

1. Tailscale on the phone, on this same tailnet. That login is already
   required for ntfy.
2. Immich from the App Store, Play Store, or F-Droid. Use a 3.3.x app
   so it matches server 3.3.5.
3. Create the admin user at `http://127.0.0.1:2283` on this computer
   first, and leave open registration off, before an untrusted device
   is on the tailnet.
4. In the app, set the server endpoint to
   `https://nixos.taile9f484.ts.net:2283`, log in, open the cloud icon,
   select the camera album (Android Camera; iOS Recents), and enable
   backup. Album sync mirrors phone albums on the server if wanted.
5. Uploads are Wi-Fi only unless changed in the app.
6. Android: exempt Immich from battery optimization. iOS: Settings >
   General > Background App Refresh for Immich. iOS schedules background
   uploads itself; opening the app uploads sooner.
7. The app checksums files and skips ones already on the server.

<https://docs.immich.app/features/mobile-backup>

## n8n

n8n is the workflow editor. On this computer it is
`http://127.0.0.1:5678`. On the tailnet it is
`https://nixos.taile9f484.ts.net:5678`. The package is n8n 2.34.6 from
nixos-26.05. Each `*.schema.js` is hardlinked to a matching `*.ts` so the
MCP node list still resolves.

Spotify OAuth must be started from a browser on this PC. The editor base
URL stays on loopback HTTP because Spotify only allows that for
`127.0.0.1`.

## Nod (services/nod)

Nod is n8n Labs' open-source personal agent (a research preview), run as a
trial. It is the upstream self-host Docker Compose stack, pinned to one Nod
commit and run by the `nod-server` unit on Podman's Docker-compatible socket.
On this computer it is `http://127.0.0.1:4310`. On the tailnet it is
`https://nixos.taile9f484.ts.net:4310`. Run `nod-token` for the sign-in token.

- Analytics, the feedback collector and the onboarding email signup are off.
- The safety check uses the selected model (`NOD_TRUST_MODEL=selected`).
- The model is set with `my.services.nod.model` (url, name, keyFile). Until
  then Nod starts with no model and one can be added in its page.
- n8n is connected in Nod's page (Apps, n8n) with the token from n8n's
  Settings, Instance-level MCP, at `https://nixos.taile9f484.ts.net:5678`
  (inside Nod's container, localhost is the container).
- The first start builds three images here; `nixctl logs nod-server` shows it.
- Remove: `my.services.nod.enable = false`. Data stays in the Podman volumes
  `nod_*` and in `/var/lib/nod-server` until deleted by hand.

## Spark (services/spark)

Off since Dec 1, 2026 (Riley): it filled the GTX 1660 SUPER. Pi is off with it, because Pi only talks to
Spark. Nothing is deleted; turning `my.services.spark.enable` and
`my.apps.pi.enable` back on restores both.

Spark-X2.6-4B Q4_K_M runs in `llama-server` from `packages/llama-cpp.nix`
(the XHToken fork for DSpark speculative decoding). The target GGUF is
`Spark-X2.6-4B-Q4_K_M.gguf`; the drafter is `Spark-X2.6-4B-DSpark.gguf`.
The model alias is `spark`. On this computer the API is
`http://127.0.0.1:8083`. On the tailnet it is
`https://nixos.taile9f484.ts.net:8083`. Model files live under
`/var/lib/llama-cpp/models`. Inference uses the GTX 1660 SUPER with context
32768. The API key comes from `secrets/llama-api-key.age`. The Nix module
path is `services/spark`.

## Speech to text (services/nemotron-speech, services/fluid-speech)

**Nemotron is off since Dec 19, 2026** (Riley's pick): the Cassini app turns
speech into text on the phone (Moonshine), so nothing here is used by the app.
The module is kept; `my.services.nemotron-speech.enable = true` brings it back.
Apps that still stream audio to the hub (0.5.1 and older) get `stt_down` while
it is off. What follows is how it runs when it is on.

Nemotron Speech Streaming EN 0.6B was the live speech-to-text for the voice
assistant. It runs NeMo toolkit 3.0.0 (float32, ~0.16 s chunks) in
`modules/services/nemotron-speech/` on the RTX 3050, unit `nemotron-speech`,
on <http://127.0.0.1:8089> (loopback only, no key yet):

- `GET /health`, `GET /ready`, `GET /v1/models`
- `POST /v1/audio/transcriptions` for whole files
- `WS /v1/audio/transcriptions/realtime` for live Opus or 16 kHz PCM16 audio

The 3050 also drives the display, so `packages/gpu-vram-guard.nix` runs it:
it refuses to start unless 3,072 MiB + 1 GiB is free on the 3050, and stops
the server if it uses more than 3,072 MiB (Riley's cap) or if free VRAM on
the card drops under 512 MiB. A stop exits 75: the unit stays failed instead
of restarting, and the deploy report lists it. See what it uses with
`nvidia-smi` and `/var/lib/nemotron-speech/service.log`.

Fluid Speech Pro (Q8_0, 940 MB) is the more accurate model for files, in
parakeet.cpp v0.6.1 (`packages/parakeet-cpp.nix`), unit `fluid-speech` on
port 8090. It is in the config but off: turning it on needs its GPU
(`my.services.fluid-speech.gpu` and `gpuName`) and VRAM cap (`capMiB`), and
the model hash, which the first build prints.

## Document OCR (services/minicpm-ocr)

MiniCPM-OCR 1.0 for Cassini: llama.cpp recognition on the GTX 1660 SUPER
(`packages/llama-cpp-upstream.nix`, unit `minicpm-ocr`, default
<http://127.0.0.1:8112>) plus a CPU layout step (`minicpm-ocr-parse` on
<http://127.0.0.1:8113>). It runs on the GTX 1660 SUPER next to
jarvis-voice (Q6_K, everything on the GPU, context 4096, unload after 5 idle
minutes), set in `hosts/nixos/default.nix`.
Tailnet Serve uses ports 8112 and 8113 when it is on. Full guide:
`docs/guides/minicpm-ocr.md`.

## Message router (services/message-router)

Decides, for each message to the voice assistant, whether the phone's own
model answers (`phone`) or Flint on Minty is woken (`flint`). It is a SetFit
classifier (Riley's pick over d1-2B, Dec 1, 2026): a small sentence-embedding
model fine-tuned on example messages, with a logistic-regression head, on the
CPU only. Unit `message-router` on <http://127.0.0.1:8091> (loopback only):

```sh
curl http://127.0.0.1:8091/route -d '{"text": "what time is it in tokyo"}'
# {"route": "phone"|"flint", "confidence": 0-1, "ms": ..., "model": "models/<id>"}
curl http://127.0.0.1:8091/feedback -d '{"text": "...", "route": "flint"}'  # a correction
curl http://127.0.0.1:8091/health
```

All example messages live in `modules/services/message-router/examples.toml`:
`[train]` to learn from and a held-out `[test]` to score with. Corrections
sent to `/feedback` (for the future thumbs-up/down toast) land in
`/var/lib/message-router/corrections.jsonl` and are trained on, never tested
on. `message-router-train` runs nightly at 04:30 and after each deploy that
changes the examples or code; it skips if nothing is new, and swaps a new
model in only if it scores at least as well on `[test]` as the running one.
`message-router-compare` scored three base models once, for picking
`my.services.message-router.baseModel`. The `router-report` workflow prints
all of it from the desktop.

## Agent access (infra/agent-access)

A narrow polkit rule lets `rileyt` start, stop, restart and reset-failed a
fixed list of units (the Cassini and Jarvis services and the AV1 loop) with no
password, and a read-only Postgres role lets him run `psql -d jarvis` checks.
No passwordless sudo; `pkexec` and every other action still ask. Run
`systemctl ...` directly (not through pkexec) for the listed units.
Guide: [docs/guides/agent-access.md](docs/guides/agent-access.md).

## Cassini /data layout (services/cassini-data)

`/data` is Cassini's home for non-default data: `/data/knowledge` (the
knowledge-base folder), `/data/postgres-index` (the Postgres tablespace
`cassini_index` for the search-index tables), `/data/cache`, and `/data/mail`.
Core records stay in the shared Postgres on `/`. The backup (still off) copies
`/data` but skips mail, the index tablespace and cache.
Guide: [docs/guides/cassini-data.md](docs/guides/cassini-data.md).

## Cassini knowledge models (services/cassini-knowledge)

Harrier OSS embeddings and Qwen3-Reranker-0.6B on the CPU via llama.cpp
(`packages/llama-cpp-cpu.nix`). Loopback `127.0.0.1:8086` and `:8110`, tailnet
HTTPS on the same ports through Tailscale Serve, no API key. Units
`cassini-harrier` and `cassini-reranker` (Cassini job 5, Dec 17 2026).

```sh
curl -s http://127.0.0.1:8086/health
curl -s http://127.0.0.1:8110/health
```

Guide: [docs/guides/cassini-knowledge.md](docs/guides/cassini-knowledge.md).

## Jarvis's voice (services/jarvis-voice)

Chatterbox Turbo text-to-speech on the GTX 1660 SUPER, picked by Riley by
ear on Dec 1, 2026 over Qwen3-TTS and Kokoro. Unit `jarvis-voice`, an
OpenAI-style API on <http://127.0.0.1:8092> (loopback only, no key yet):

```sh
curl http://127.0.0.1:8092/v1/audio/speech -H 'Content-Type: application/json' \
  -d '{"input": "Good evening, Riley.", "response_format": "mp3"}' -o hello.mp3
```

Formats: mp3 (default), wav, flac, opus, aac, pcm (raw 24 kHz 16-bit mono).
`model` and `voice` are ignored, and `speed` is not supported. Replies carry
`X-Generation-Seconds` and `X-Audio-Seconds`. `GET /health` is 503 until the
model is loaded. Input up to 4,096 characters is spoken in pieces of whole
sentences of up to 350 characters, one request at a time.

The voice is `modules/services/jarvis-voice/voice.flac`: a 6.6 s clip that
Qwen3-TTS VoiceDesign made from a text description ("Male voice, low and
steady, a touch of warmth, unhurried, crisp consonants, no robotic effect",
seed 7103, no real person's voice), picked by Riley by ear on Dec 17, 2026.
Chatterbox copies its timbre on start-up. The earlier clip (a calm British AI
butler, picked Dec 1) is in git history.
Python packages are pinned in `requirements.txt` and installed into a uv
venv in `/var/lib/jarvis-voice-tts` (rebuilt only when that file changes); the
weights come from Hugging Face at a pinned revision, once. So the first
start takes a few minutes. `packages/gpu-vram-guard.nix` runs it on the 1660
SUPER by UUID, capped at 5,000 MiB; the RTX 3050 is never used. Each start
logs to `/var/lib/jarvis-voice-tts/service.log` (the one before is
`service.log.1`), readable without sudo.

`.github/workflows/tts-check.yml` (run by hand) speaks a test script on the
desktop, prints the timings, has Nemotron Speech write down what it heard,
and prints the clip as base64. The voice samples that led to the pick
(Kokoro George, Qwen3-TTS, Chatterbox Turbo, CPU and GPU) were made by a
one-off job, since removed; they are in the project files, `jarvis-voice/`.

## Pi

Pi is the terminal coding agent (`pi` from `pi-coding-agent`). It uses
`http://127.0.0.1:8083` with model `spark`. The agent directory is
`/etc/nixos/pi` (`PI_CODING_AGENT_DIR`), so the same `models.json`,
`settings.json`, `APPEND_SYSTEM.md`, and skills apply in any working
directory. That directory is this repo. Extensions go in `pi/extensions/`
and load everywhere: a `name.ts` file, or a folder with `index.ts` or a
`package.json` `pi.extensions` list. Pi reads TypeScript directly. Session transcripts go to
`~/.local/state/pi/sessions` and are not committed. `auth.json`,
`trust.json`, and `models-store.json` are gitignored because Pi writes them
beside the config. The nixos-managing skill there is Part 1 only. Force it
with `/skill:nixos-managing`. Installed packages are
`@juicesharp/rpiv-ask-user-question` (the model asks with fixed choices)
and `pi-memory` (markdown notes in `~/.local/state/pi/memory`). Search
across those notes needs `qmd`, which is not installed. Pi must not start its own llama.cpp server;
Spark on the GTX 1660 SUPER is the only inference backend.

## RustDesk

RustDesk is the remote desktop host for Android on the tailnet. Direct
access is TCP port 21118 on `tailscale0` only. The client is
`rustdesk-flutter` from nixpkgs-unstable, the Wayland Flutter client.

## Rust game server

`modules/gaming/rust-server.nix` runs a Rust dedicated server with the Carbon mod framework as a native systemd service, tailnet only (game 28015/UDP, query 28017/UDP, RCON 28016/TCP on `tailscale0`). Everything is 10000x, crafting is instant, the map is 3000 with a new random seed each forced wipe, 10 slots. It restarts itself on wipe day (first Thursday, 2 PM) to install Facepunch's update. Game files live in `/var/lib/rust-server`. Guide: `docs/guides/rust-server.md`.

## Steam

Steam is `modules/gaming/steam.nix`. The client comes from Nix. Games, workshop files, and Wallpaper Engine stay in `/games/steam-library` on the root disk (`~/.local/share/Steam/steamapps` points there). That directory is not in the Nix store, so a reboot or rebuild does not delete it. Install Wallpaper Engine from inside Steam after logging in. Do not put the library on the NTFS drive at `/mnt/game-drive`.

## nixctl-bridge

The nixctl-bridge service listens on `127.0.0.1:8094` for the Discord
operator. Read-only `nixctl` commands run immediately. A command saved
earlier runs as saved. Anything else waits for approval in Discord.

## homelab-ask-bot

`modules/services/homelab-ask-bot.nix` runs a Discord DM bot that forwards
questions from one allowed user to the n8n webhook
`http://127.0.0.1:5678/webhook/ask-homelab` and replies with n8n's answer.
It connects outbound to Discord only (no listener port). Credentials live in
`~/.config/homelab-ask-bot/` and are not in git. The package is built from
`packages/homelab-ask-bot/`.

## status-pages

`modules/services/status-pages.nix` exposes read-only loopback endpoints for
n8n homelab workflows: Prometheus node exporter metrics at
`http://127.0.0.1:9100/metrics` and the systemd journal gateway at
`http://127.0.0.1:19531`. Nothing is opened on the LAN. Since Dec 7, 2026
Tailscale Serve also publishes both on the tailnet, with no sign-in
(`nixos.taile9f484.ts.net:9100` and `:19531`), for their Homepage cards.

## Backups

`modules/infra/backup.nix` backs the desktop up to Google Drive every night
at 5:00 AM with restic, through rclone (`gdrive:Backups/desktop`). It dumps
every Postgres database first, then copies Immich, the dump, the Sonarr,
Radarr, Lidarr, Jellyfin and Grafana settings, `/var/lib/private` and the
home folder. It keeps 7 daily, 4 weekly and 12 monthly snapshots, prunes
after each run, and then checks the structure plus 1% of the data. The music
library is left out (lidarr-drive copies it).

It is off until two secrets exist. Run both from `/etc/nixos`, then commit
and push the two `.age` files:

1. The repository password. This makes a random one and encrypts it without
   showing it, and refuses to replace an existing one (a new password would
   lock out the backups made with the old one):

   ```
   [ ! -e secrets/restic-password.age ] && head -c 32 /dev/urandom | base64 | AGENIX_RULES=secrets/secrets.nix agenix -e restic-password.age
   ```

2. The Drive sign-in, once you have your own Google client ID (rclone's
   shared one stops working during 2026). The app must be published, not left
   in Testing, or the sign-in expires after a week
   (https://rclone.org/drive/#making-your-own-client-id):

   ```
   drive-signin
   ```

Restores: `sudo restic-desktop snapshots`, then
`sudo restic-desktop restore latest --target /tmp/restore --include <path>`.
The Postgres dump is `/var/backup/postgresql/all.sql` inside the snapshot.

## lidarr-drive

`modules/services/arr/lidarr-drive.nix` uses the existing user rclone config
(`gdrive`) to copy only files that are not already on Drive from
`/vault/media/library/music` to `gdrive:Lidarr`, nightly at 3:00 AM
`America/Chicago`. The module is enabled in `hosts/nixos/default.nix`. The
copy needs `services/arr/media` for the library paths.

## VPN

`modules/network/pia.nix` logs in with the age secret and writes
`/etc/wireguard/pia.conf` at start. That file is mode `0600` and is not in
git. The tunnel uses routing table `51820`. qBittorrent traffic sourced from
the tunnel address uses that table. The desktop default route stays on
`enp132s0`.

Prowlarr lookups are marked and sent through the same table. Traffic to
`127.0.0.1` and to the Tailscale range `100.64.0.0/10` is not marked, so
the local apps and a browser on the tailnet can still reach Prowlarr.
Sonarr, Radarr, and Lidarr are not marked.

Prowlarr and qBittorrent may only use `lo`, `pia`, and `tailscale0`
(systemd `RestrictNetworkInterfaces`). That is the kill switch: when the
tunnel is down, while a service is starting before its routing is in place,
or for IPv6, which the IPv4 mark does not cover, traffic that would leave
through `enp132s0` is dropped instead of using the home address. It also
covers qBittorrent's own HTTP requests (RSS, `.torrent` URLs), which do not
follow its `Interface = pia` binding.

The PIA scripts give curl the username, password, and tokens on stdin
(`curl -K -`), not on its command line, so other local accounts cannot read
them with `ps`. The connect script checks that PIA's answer is an address, a
WireGuard key, and a port before writing it into `pia.conf`, whose `PostUp`
lines `wg-quick` runs as root.
The forwarded-port keepalive runs every 15 minutes. The listen port in
`modules/services/arr/qbittorrent.nix` has to match the port PIA assigned.

## Development shell

`nix dev` opens one development shell from any directory. Nix 2.34 has no
`dev` command, and bash cannot alias a two-word command, so
`modules/dev/shell.nix` installs a shell function named `nix`. That function
sends only `nix dev` to `dev/flake.nix`. Every other `nix` command still runs
the real Nix binary. The function is in the interactive shell startup, so a
terminal that was already open does not have it until that terminal starts a
new shell.

The shell is its own flake, not an output of the system flake. It sits in
`dev/` so `modules/default.nix` does not import it as a NixOS module. Its
nixpkgs pin is `nixos-26.05`, locked in `dev/flake.lock`, separate from the
system `flake.lock`. The shell provides git, python3, uv, nodejs, rustc,
cargo, go, gcc, and pkg-config.

Add or remove a tool by editing the package list in `dev/flake.nix`, then
`git add` that file. Nix only sees files git is tracking. The next `nix dev`
uses the new list. That edit does not need `nixctl apply`. Arguments after
`dev` are passed through, so `nix dev -c python3` runs that command inside
the shell.

Turn the command off with `nixctl disable dev/shell`, then
`nixctl apply "disable nix dev"`. The flake files can stay.

## Android app testing (dev/android-testing)

Lets Claude Code, Cursor and `agy` test Cassini and other apps through the
real UI, the way a developer would: install, launch, look, tap, type, read
logs and crashes, and save the steps as tests that rerun. Riley's picks
(Dec 3 2026): both test tools, both devices, Studio on the Nix SDK.

- One SDK (API 36, Google APIs x86_64 image, build tools 35.0.0 and 36.0.0,
  emulator, platform tools), linked at `/etc/android-sdk`. `ANDROID_HOME`,
  `ADB` and `GRADLE_OPTS` (aapt2 override, so Gradle builds work on NixOS)
  point there. Turning the module on accepts Google's Android SDK licence.
- `android-studio` runs on that same SDK. Studio's SDK Manager cannot change
  it (read-only store); new SDK parts are added in the module.
- Devices: the `cassini-test` emulator (`android-emu start|stop|status|reset`,
  headless and CPU-rendered so it takes no VRAM; `--window` to watch it) and
  the Fold 7 on a USB cable. No wireless debugging. NixOS 26.05 removed
  `programs.adb`; systemd's uaccess rules give the logged-in user the phone.
  The user is in `kvm` for the emulator.
- Test tools: Maestro (unstable overlay, `maestro mcp` + YAML flows under
  `.maestro/` in each app repo) and mobile-mcp (npx, pinned to one version
  in the module). `scrcpy` mirrors either device on the desktop.
- `android-agents-setup` registers both MCP servers with Claude Code (user
  scope, through `claude mcp`), Cursor (`~/.cursor/mcp.json`) and `agy`
  (`~/.gemini/config/mcp_config.json`), keeping every other entry, and puts
  the testing guide in `~/.claude/skills/android-ui-testing/`. The guide is
  also `/etc/android-testing/GUIDE.md`. Run it again after a change.
- On the Fold the agents never uninstall, clear data, send, pay or change
  settings without Riley's yes (rules in the guide).

Turn it off with `nixctl disable dev/android-testing`.

## Claude Code Remote Control (dev/claude-remote)

Keeps `claude remote-control` running all the time in `~/duet-work`, so
Riley's Claude chats can start sessions on this machine whenever they need
to read, edit, run or debug something (Riley's pick, Dec 4 2026; Minty runs
the same server from its own unit file).

- Claude Code comes from the unstable pin (Remote Control from Claude chats
  needs 2.1.302 or newer; 26.05 has 2.1.223). Nix decides the version.
- A user service, `claude-remote-control`, with lingering on: it starts at
  boot without a login and restarts if it stops (it exits after about 10
  minutes without network).
- One-time step: run `claude` in `~/duet-work`, sign in with the Claude
  account and trust the folder, then
  `systemctl --user restart claude-remote-control`. Until the sign-in exists
  the service is skipped, not failed.
- Check it: `systemctl --user status claude-remote-control` and
  `journalctl --user -u claude-remote-control`.

Turn it off with `nixctl disable dev/claude-remote`.

## Git and deploy

The repo is `riley1802/Nix-forge`. Day-to-day changes deploy through GitOps,
not by pushing straight to `main`.

1. Edit and commit on branch `staging`, then push `staging`. Pull requests
   go into `staging` too (set the base by hand: the repo's default branch is
   `main`).
2. `.github/workflows/check.yml` runs on the self-hosted runner `nixos` (label
   `nix-forge`): `lint` (`nixfmt`, `statix`, `deadnix`), `build`
   (`nix flake check --show-trace` and `nix build`), then `promote`.
3. When the job is green, `promote` fast-forwards `main` to that exact commit.
4. Comin (`modules/core/comin.nix`) polls `main` every 60 seconds and switches
   this desktop to the new generation.

To undo a bad change: `git revert` on `staging` and push. Never force-push
`main`; Comin refuses it.

GitHub Free can't lock `main` on a private repo, so a hand push to `main`
would skip the check and still deploy. `.githooks/pre-push` refuses pushes to
`main` from this machine. Turn it on once, from `/etc/nixos`:

```sh
git config core.hooksPath .githooks
```

The same gap covers pull requests: `.github/workflows/pr-base.yml` puts a red
X on any PR aimed at `main`. If something lands on `main` anyway, the next
promote fails with "staging is behind main"; fix it with a PR into `staging`
that merges `origin/main`.

Local `nixctl` tools still exist for map, status, logs, and one-off applies on
the machine. GitOps is how committed changes reach the running system after
they land on `main`.

## Apply and validate

Run `nixctl map` to see which modules are on. For work that is not going
through Git yet, `nixctl apply "what changed"` builds the config, activates it
as a test, and keeps it only if no new service is broken. It may commit
locally; it does not push. Agent rules are in `nix-agent.md`. The short loader
is `AGENTS.md`. `agent.md` points Cursor at those files.

nixctl is not on the running system until the next switch. Run this once
from `/etc/nixos`:

```sh
pkexec nixos-rebuild switch --flake /etc/nixos
```

After that, `nixctl status` should print `RESULT: OK`. Later changes are
`nixctl apply "what changed"`. If a switch misbehaves, `nixctl rollback`
returns to the previous generation.

## OpenSSH

OpenSSH is the remote shell for this workstation and the Linux Mint laptop
`rileys-minty`. Both machines are on the `taile9f484.ts.net` tailnet. SSH is
not exposed on the LAN or the public internet: `sshd` listens on port 22, and
the firewall accepts that port only on `tailscale0`.

`services.openssh.openFirewall` stays false because its NixOS default would
open port 22 on every interface. Password authentication,
keyboard-interactive authentication, and root login are disabled. The only
allowed account on this machine is `rileyt`. Login from the laptop uses the
public key installed in `/home/rileyt/.ssh/authorized_keys`. That file and
the private keys under `/home/rileyt/.ssh/` are local state; they are not
stored in this repository.

The system SSH client alias is:

```text
ssh laptop
```

It connects to `riley@rileys-minty.taile9f484.ts.net`. The laptop account is
`riley`, which is a different name from the `rileyt` account on this
workstation. From the laptop, this machine is:

```text
ssh rileyt@nixos
```

`nixos` resolves through Tailscale MagicDNS. The same host is
`nixos.taile9f484.ts.net`.

On the laptop, OpenSSH must be installed and the public key from
`/home/rileyt/.ssh/id_ed25519.pub` must be present in
`/home/riley/.ssh/authorized_keys`. `apt update` on that machine can fail
while the Spotify or Cursor apt repositories have missing signing keys. The
install can continue with `sudo apt update || true` and then
`sudo apt install -y openssh-server`. If `ufw` is active, allow TCP port 22
on `tailscale0` only.

Useful checks:

```sh
systemctl status sshd
ssh -G laptop
tailscale status
```

## Hardware configuration

`hosts/nixos/hardware-configuration.nix` records the current root, EFI, and swap UUIDs,
the detected initrd modules, Intel CPU microcode, KVM support, and Intel NPU
support. Re-run `nixos-generate-config` after disk or platform changes and
review the generated diff instead of hand-editing this file.

Because disk UUIDs and the username are machine-specific, review this
repository before publishing it publicly. The age file is encrypted, and it
is safe to commit. Plaintext credentials are not.
