# Homepage

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/homepage.nix` · **Last checked:** 2026-12-07 (built and run from the config; not yet checked live on the desktop)

Homepage is one start page for everything you run on the tailnet. Each service is a card that opens it, with a status dot that turns green when the service answers. The top bar shows your drives, CPU temperature, and the date and time.

## At a glance
| | |
|---|---|
| Address | https://nixos.taile9f484.ts.net:3010 (tailnet only, no sign-in) |
| Local port | 127.0.0.1:3010 (on this PC: http://127.0.0.1:3010) |
| Unit | `homepage-dashboard.service` |
| Config | `modules/services/homepage.nix` (cards, top bar, bookmarks, look) |
| Files it writes | `/etc/homepage-dashboard/*.yaml` (made by Nix on every deploy; don't edit them by hand) |
| Secrets | `/var/lib/homepage-keys/keys.env`: Immich and Jellyfin API keys, root-only, **not in git**. Written by `pkexec homepage-keys` |
| Start page | Chrome on the desktop opens it at startup (recommended policy `/etc/opt/chrome/policies/recommended/homepage.json`, changeable in Chrome's Settings) |

## How it's set up
Sources: `modules/services/homepage.nix`, `modules/network/tailscale.nix`, the "Homepage plan" tab in your Homelab Map sheet.

- The stock NixOS `homepage-dashboard` module, official widgets only, no custom CSS or JavaScript.
- It listens on `127.0.0.1:3010` only. Tailscale Serve gives HTTPS on port 3010 of the desktop's tailnet name, and the firewall accepts 3010 on `tailscale0` only. The home network can't reach it.
- Look: dark theme, zinc grey. The zinc theme's background is a very dark grey (close to black, not pure black), because pure black would need custom CSS.
- Icons are Material Design Icons copied into the Homepage package with a white fill, so the page loads nothing from outside services. The icon list is `icons` in the module; a new icon name has to be added there.
- Status dots: desktop services are checked on their loopback address (faster and no tailnet hop). Minty services are checked over the tailnet. 401 and 403 count as up (the service answered); 404 and above count as down.
- The Jellyfin and Immich cards read their numbers with API keys from `/var/lib/homepage-keys/keys.env`. Until the keys are saved, those two cards show an error under them. Their status dots still work.

### What's on it
| Group | Card | Opens | Status check |
|---|---|---|---|
| Media | Jellyfin (live stats, now playing) | http://100.84.132.3:8096 | `127.0.0.1:8096/health` |
| Media | Immich (photo counts) | https://nixos.taile9f484.ts.net:2283 | `127.0.0.1:2283/api/server/ping` |
| Media | Seerr | http://100.84.132.3:5055 | `127.0.0.1:5055` |
| Media | Sonarr, Radarr, Lidarr, Prowlarr | http://100.84.132.3:8989, :7878, :8686, :9696 | `/ping` on each |
| Media | Bazarr | http://100.84.132.3:6767 | `127.0.0.1:6767` |
| Media | qBittorrent (live speeds and counts, no key needed) | http://100.84.132.3:8080 | `127.0.0.1:8080/api/v2/app/version` |
| Media | Cleanuparr | https://nixos.taile9f484.ts.net:11011 | `127.0.0.1:11011` |
| Infra | Grafana | https://nixos.taile9f484.ts.net:3000 | `127.0.0.1:3000/api/health` |
| Infra | Prometheus | https://nixos.taile9f484.ts.net:9090 | `127.0.0.1:9090/-/ready` |
| Infra | Loki (plain text status list; read logs in Grafana) | https://nixos.taile9f484.ts.net:3100/services | `127.0.0.1:3100/ready` |
| Infra | What's running | https://nixos.taile9f484.ts.net:8098 | `127.0.0.1:8098` |
| Infra | What's running on Minty | https://rileys-minty.taile9f484.ts.net:8098 | that address |
| Infra | Uptime Kuma | https://nixos.taile9f484.ts.net:3001 | `127.0.0.1:3001` |
| Infra | Portainer | https://nixos.taile9f484.ts.net:9443 | `127.0.0.1:9000` |
| Infra | ntfy | https://nixos.taile9f484.ts.net:2586 | `127.0.0.1:2586/v1/health` |
| Infra | Vaultwarden | https://nixos.taile9f484.ts.net:8222 | `127.0.0.1:8222/alive` |
| Infra | FreshRSS | https://nixos.taile9f484.ts.net:8095 | `127.0.0.1:8095` |
| Infra | n8n | https://nixos.taile9f484.ts.net:5678 | `127.0.0.1:5678/healthz` |
| Infra | Nod | https://nixos.taile9f484.ts.net:4310 | `127.0.0.1:4310` |
| Infra | Cassini hub | https://nixos.taile9f484.ts.net:8443 | `127.0.0.1:8093/v1/health` |
| Infra | RustDesk | (no web page: 100.84.132.3, port 21118 in the RustDesk app) | none |
| Infra | Rust server | (no web page: in Rust press F1, `client.connect 100.84.132.3:28015`) | none |
| Infra | Desktop metrics (node exporter) | https://nixos.taile9f484.ts.net:9100/metrics | `127.0.0.1:9100/metrics` |
| Infra | Desktop journal (journal gateway) | https://nixos.taile9f484.ts.net:19531/browse | `127.0.0.1:19531/browse` |
| Infra | Minty metrics (node exporter) | http://100.117.150.108:9100/metrics | same |
| Infra | Minty journal (journal gateway) | http://100.117.150.108:19531/browse | same |
| AI | PolyStrata (Qwen4, Qwen3.6, Flint) | https://rileys-minty.taile9f484.ts.net:8090 | `/health` |
| AI | Qwen Code (phone; open your phone link, the card's link has no token) | https://rileys-minty.taile9f484.ts.net:4170 | `/` |
| AI | Open WebUI | http://100.117.150.108:3000 | `/health` |
| AI | SearXNG | https://nixos.taile9f484.ts.net:8888 | `127.0.0.1:8888/healthz` |
| AI | Harrier embeddings | https://nixos.taile9f484.ts.net:8086 | `127.0.0.1:8086/health` |
| AI | Qwen3 reranker | https://nixos.taile9f484.ts.net:8110 | `127.0.0.1:8110/health` |
| AI | Crawl4AI (playground; token needed) | https://nixos.taile9f484.ts.net:11235/playground | `127.0.0.1:11235/health` |
| AI | OpenHands (day agent; key needed) | https://nixos.taile9f484.ts.net:8100 | `127.0.0.1:8100/canvas/` |
| AI | OpenHands Night (night agent; key needed) | https://nixos.taile9f484.ts.net:8101 | `127.0.0.1:8101/canvas/` |
| AI | MiniCPM-OCR (document OCR for Cassini) | https://nixos.taile9f484.ts.net:8113 | `127.0.0.1:8113/health` |
| GitHub | Nix-forge, Pull requests, Deploys | github.com links | none |
| Devices | Minty, Raspberry Pi | (no link) | ping 100.117.150.108, 100.96.188.54 |

Bookmarks: My Buff Portal (https://mybuff.wtamu.edu/), your GitHub profile, Pi-hole admin (http://100.96.188.54/admin).

Added Dec 8, 2026: Qwen Code (phone), see [qwen serve](qwen-serve.md).

Added Dec 8, 2026: SearXNG and Crawl4AI (the local research tools you picked for the brain-dump planner and the overnight agent).

Added Dec 17, 2026: Harrier embeddings and Qwen3 reranker ([cassini-knowledge](cassini-knowledge.md)).

Added Dec 17, 2026: MiniCPM-OCR (document OCR for Cassini). The card lives in `modules/services/homepage.nix` inside `lib.optionals config.my.services.minicpm-ocr.enable` and only appears after you turn the service on.

Added Dec 7, 2026 (your picks): qBittorrent; Prometheus and Loki; desktop metrics and journal. Prometheus, Loki, the node exporter and the journal gateway went on Tailscale Serve for this, with no sign-in, like Minty's.

## Hook it up
1. **Make an Immich API key.**
   Why: the Immich card's photo, video and storage counts.
   In Immich (https://nixos.taile9f484.ts.net:2283): your profile picture (top right), Account Settings, API Keys, New API Key. Give it the `server.statistics` permission (or all permissions). Keep the page open with the key showing.
   Check: the new key is listed.
2. **Make a Jellyfin API key.**
   Why: the Jellyfin card's library counts and now playing.
   In Jellyfin (http://100.84.132.3:8096): Dashboard, API Keys, the + button, name it `homepage`. Keep the page open.
   Check: the key is listed.
3. **Save both keys.**
   In a terminal on the desktop, run this first (it waits for you, and the paste doesn't show):
   ```sh
   pkexec homepage-keys
   ```
   When it asks, copy the Immich key, paste, Enter. Then the Jellyfin key, paste, Enter. An empty Enter keeps the key that's already saved.
   Check: it prints `Immich key: OK`, `Jellyfin key: OK` and `Saved. Homepage restarted`. On the page, both cards show numbers.

## Use it
- Click a card to open the service in a new tab.
- Hover a status dot for the HTTP status and response time. Green is up, red is down.
- The Devices cards ping Minty and the Pi; hover for the ping time.
- Search: start typing on the page to filter cards (Homepage's built-in quick launch).

## Change what's on it
Everything is in `modules/services/homepage.nix`; a deploy rewrites the page.

- **Add a service:** copy a `card` block in the right group. `href` is the address you open (Serve HTTPS address, or `http://` plus the tailnet IP for plain HTTP pages, because Chrome forces HTTPS on `*.ts.net`). `siteMonitor` is the address the dot checks (loopback for desktop services).
- **Add a widget:** only widgets from https://gethomepage.dev/widgets/. If it needs a key, add a line to `homepage-keys` and the file it writes, and use `{{HOMEPAGE_VAR_NAME}}` in the module.
- **Bring qBittorrent back:** add a card in Media with the `qbittorrent` widget (https://gethomepage.dev/widgets/services/qbittorrent/); it needs its WebUI username and password in the keys file.
- **Rule:** every service on any device that is on Tailscale goes on this page, in the same change that adds or moves it (`nix-agent.md`, Homepage rule).

## Start, stop, restart
Each asks for your password.
```sh
pkexec systemctl restart homepage-dashboard
```
```sh
pkexec systemctl stop homepage-dashboard
```
```sh
pkexec systemctl start homepage-dashboard
```
To turn it off for good: `my.services.homepage.enable = false;` in `hosts/nixos/default.nix`, then deploy. The Serve route on 3010 goes off with it.

## Monitor it
```sh
systemctl status homepage-dashboard --no-pager
```
```sh
journalctl -u homepage-dashboard -n 50 --no-pager
```
```sh
curl -sI http://127.0.0.1:3010
```
The last one should say `200`.

## Troubleshooting
| Symptom | Likely cause | Check | Fix |
|---|---|---|---|
| Page says "Host validation failed" | The address isn't in `allowedHosts` | `journalctl -u homepage-dashboard -n 20` shows the host it got | Add that host to `allowedHosts` in the module |
| Page doesn't load from the phone | Phone off the tailnet, or Serve route missing | `tailscale serve status` lists `:3010` | `pkexec systemctl restart tailscale-serve` |
| Jellyfin or Immich card shows an API error | Keys not saved, or a key was deleted in the app | `pkexec homepage-keys` and read the OK/REJECTED lines | Make a new key in the app and run it again |
| A dot is red but the service works | Its check address answers 404 or higher | Hover the dot for the status | Point `siteMonitor` at a health path that answers 200 |
| A drive shows nothing | Drive not mounted, or `df` doesn't list it | `df -h /mnt/game-drive` | Mount it (see [Disks](disks.md)) |
| Page looks old after a deploy | Browser cache | Ctrl+Shift+R | |

## Remove it
Set `my.services.homepage.enable = false;` and deploy. Then, if you want the keys gone too: `pkexec rm -r /var/lib/homepage-keys`.

## Tested
Built from this config in a clean NixOS 26.05 evaluation on Dec 7, 2026, then run on its own: the page answered 200 with every group and bookmark, the white icons loaded locally, the disk reading worked and the ping check ran. Dec 7, 2026 additions (qBittorrent, Prometheus, Loki, desktop metrics and journal): built the same way, all five cards showed, and the qBittorrent card read live numbers from a stand-in qBittorrent on 127.0.0.1 with no key. The four new Tailscale routes were checked in the built serve script only. Not yet checked on the desktop itself: the live status dots, CPU temperature, the drives on `/vault`, `/data` and `/mnt/game-drive`, the Jellyfin and Immich numbers, and Chrome's start page.
