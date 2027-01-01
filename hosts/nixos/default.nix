# Control panel for the computer "nixos": which modules are on, plus
# settings that belong to this machine only.
{
  imports = [
    ./hardware-configuration.nix
    ./packages.nix
    ./home.nix
  ];

  networking.hostName = "nixos";
  my.user = "rileyt";
  my.tailnetHost = "nixos.taile9f484.ts.net";
  my.lanInterface = "enp132s0";

  # nixctl: modules (one line per module that is on; nixctl enable/disable edit these lines)
  my.desktop.rustdesk.enable = true;
  my.dev.shell.enable = true;
  my.agents.claude-remote.enable = true; # Always-on Claude Code Remote Control in ~/duet-work, so Claude chats can work on this machine
  my.dev.android-testing.enable = true; # Android app testing: SDK, emulator, Studio, Maestro + mobile-mcp for Claude Code, Cursor and agy
  # Minty's agents (~/.ssh/overnight-phone): phone tools only, no shell.
  my.dev.android-testing.remoteAgentKeys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIb6mq8UdY2XbD9OmlvOPd9c0bVdZSXLmX1rCir8HDRi overnight-phone"
  ];
  my.gaming.rust-server.enable = true; # Rust server with Carbon, everything 10000x, tailnet only (Riley, Dec 8 2026); runs only while Rust is open on Minty
  my.monitoring.status-pages.enable = true;
  my.desktop.openlogi.enable = true; # OpenLogi: Logitech MX Master 4 support (https://openlogi.org)
  my.desktop.chrome.enable = true; # Chrome/Chromium DNS policy tweaks for this machine
  my.desktop.kdeconnect.enable = true; # KDE Connect: link phone and desktop (SMS, notifications, etc.)
  my.desktop.plasma.enable = true; # KDE Plasma desktop session and related defaults
  my.system.disks.enable = true; # Mount vault, data disk, and game drive
  my.system.nvidia.enable = true; # Proprietary NVIDIA graphics driver stack
  my.network.dnsproxy.enable = true; # Encrypted DNS forwarder (e.g. DoH/DoT upstream)
  my.network.firewall.enable = true; # Keep global port ranges empty; each service opens its own interface
  my.network.networkmanager.enable = true; # NetworkManager for wired/wifi/VPN UI and profiles
  my.network.openssh.enable = true; # SSH server, restricted for Tailscale access
  my.network.pia.enable = true; # Private Internet Access VPN via WireGuard with split tunneling
  my.network.tailscale.enable = true; # Tailscale mesh VPN / remote access
  my.media.bazarr.enable = true; # Bazarr: subtitle downloads for Sonarr/Radarr libraries
  my.media.cleanuparr.enable = true; # Cleanuparr: clean up media the *arr stack no longer tracks
  my.media.jellyfin.enable = true; # Jellyfin: home media server (stream your library)
  my.media.lidarr.enable = true; # Lidarr: music collection automation (“Sonarr for music”)
  my.media.lidarr-drive.enable = true; # Nightly 3:00 AM copy of the Lidarr library to Google Drive
  my.media.media.enable = true; # Shared media library paths (storage layout for *arr)
  my.media.prowlarr.enable = true; # Prowlarr: indexer manager for the *arr apps
  my.media.qbittorrent.enable = true; # qBittorrent: torrent client used by *arr
  my.media.radarr.enable = true; # Radarr: movie library automation
  my.media.seerr.enable = true; # Seerr (Jellyseerr): request UI for Jellyfin + *arr
  my.media.sonarr.enable = true; # Sonarr: TV library automation
  my.system.app-controls.enable = true; # Start, stop and restart 21 apps' services without a password, for the app cards on Minty
  my.system.podman.enable = true; # Podman: container engine, with a Docker-compatible socket
  my.apps.immich.enable = true; # Immich: self-hosted photo/video backup and gallery
  my.apps.n8n.enable = true; # n8n: workflow automation editor on port 5678
  my.apps.n8n-export.enable = true; # n8n export: nightly 4 AM JSON copy of every workflow, 30 nights kept; a failed run posts to ntfy "backup"
  my.dev.ledger-rush-signing-key.enable = true; # Ledger Rush's signing key, decrypted and checked at boot
  my.dev.ledger-rush-release.enable = true; # Ledger Rush runner: signs and publishes release APKs; off until its token file exists
  my.apps.ntfy.enable = true; # ntfy: simple HTTP-based push notifications
  my.apps.freshrss.enable = true; # FreshRSS: feed reader, HTTPS on :8095 through Tailscale Serve, data in the shared Postgres
  my.apps.vaultwarden.enable = true; # Vaultwarden: password server, HTTPS on :8222 through Tailscale Serve
  my.apps.home-assistant.enable = true; # Home Assistant: smart home hub for the Echo Dot, HTTP on :8123, tailnet and home network
  my.apps.voice.enable = true; # Voice assistant for the Echo Dot: Moonshine hears, desktop Qwen4 thinks, Piper talks; this desktop only
  my.apps.home-assistant.lanSubnet = "192.168.50.0/24"; # The home network; the Echo Dot fetches its spoken replies from here
  my.monitoring.whats-running.enable = true; # What's running: read-only page of services and programs on :8098
  my.monitoring.whats-running.alerts.enable = true; # Phone alerts through ntfy ("uptime") when a service crashes or stops answering
  # The Pi's Pi-hole, at home and over Tailscale. The second one fails alone
  # when Tailscale can't reach the Pi.
  my.monitoring.whats-running.checks."Pi-hole (home network)".url = "http://192.168.50.112/admin/";
  my.monitoring.whats-running.checks."Pi-hole (Tailscale)".url = "http://100.96.188.54/admin/";
  my.monitoring.homepage.enable = true; # Homepage: start page for every tailnet service, HTTPS on :3010 through Tailscale Serve
  my.agents.t3code.enable = true; # T3 Code: agents control plane for phone and voice, Qwen4 from PolyStrata through OpenCode, HTTPS on :3773 through Tailscale Serve, pairing sign-in
  my.agents.searxng.enable = true; # SearXNG: private search for agents, HTTPS on :8888 through Tailscale Serve, JSON on
  my.agents.crawl4ai.enable = true; # Crawl4AI: web pages to Markdown for agents, Podman, HTTPS on :11235 through Tailscale Serve, token sign-in
  my.agents.qwen4-3050.enable = true; # Qwen4 on the RTX 3050, 256K context: PolyStrata, HTTPS on :8090 through Tailscale Serve, key sign-in
  my.agents.qwen4-1660.enable = true; # Qwen4 on the GTX 1660 SUPER, 128K context: PolyStrata, HTTPS on :8091 through Tailscale Serve, key sign-in
  # The benchmark's copy of the model files; copied once. Drop this line when that folder is deleted.
  my.agents.qwen4.seedDir = "/home/rileyt/duet-work/qwen4-desktop-trial/models-pr";

  # Set once at install. Never change it.
  system.stateVersion = "26.05";
}
