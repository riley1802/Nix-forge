# SearXNG

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/searxng.nix` · **Last checked:** 2026-12-08

SearXNG is a private search engine you host yourself. It asks many search engines (Google, Bing, DuckDuckGo, Wikipedia and others) at once and merges the results, with no account and no search history. It's the search half of the local research tools you picked on Dec 8, 2026: agents (the overnight agent on Minty, the Cassini hub's daily research job) search with SearXNG, then read the pages with [Crawl4AI](crawl4ai.md). You can use it in the browser too.

## At a glance
| | |
|---|---|
| Address | https://nixos.taile9f484.ts.net:8888 (tailnet only, no sign-in) |
| Local port | 127.0.0.1:8888 |
| Unit | `searx.service` (the server), `searx-init.service` (writes the settings file at start), `searxng-secret.service` (makes the secret key once) |
| Config | `modules/services/searxng.nix` |
| Data | none kept. The settings file is rebuilt in `/run/searx` at every start |
| Secrets | `/var/lib/searxng-secret/env`: the secret key, made on this desktop, not in git. Nothing for you to paste |

## How it's set up
Sources: `modules/services/searxng.nix`, `modules/network/tailscale.nix`, `modules/services/homepage.nix`, `hosts/nixos/default.nix`.

- The stock NixOS module (`services.searx`) with the `searxng` package from nixpkgs (version `0-unstable-2026-05-16`). No container.
- It listens on `127.0.0.1:8888` only. Tailscale Serve gives HTTPS on 8888 of the tailnet name, with no sign-in: the tailnet is the lock, like FreshRSS. That's how Minty reaches it.
- The Cassini hub reaches it on `http://127.0.0.1:8888` (the hub's unit allows loopback). The hub's research job is part of the Cassini plans and isn't built yet.
- JSON answers are on (`search.formats = [ html json ]`). SearXNG only serves HTML unless JSON is listed, so agents get JSON with `format=json`.
- Safe search is off (`safe_search = 0`), the image proxy is on (pictures load through SearXNG, so search engines' image hosts don't see your browser), and the limiter is off. The limiter is rate limiting for public servers; it needs Valkey and this one isn't public.
- Everything else is SearXNG's own default settings (`use_default_settings`), including which engines it asks.
- Secret key: `searxng-secret.service` makes a random key the first time and leaves it alone after that. `searx-init` copies it into the settings file at each start.
- Homepage: a SearXNG card in the AI group, with a status dot from `/healthz`.

## Hook it up
Nothing to set up. After the deploy:
1. **Open it.**
   On a tailnet device open https://nixos.taile9f484.ts.net:8888.
   Check: the search page loads; a search shows results.
2. **Try the JSON answer agents use.**
   ```sh
   curl -s 'http://127.0.0.1:8888/search?q=nixos+searxng&format=json' | head -c 600
   ```
   Check: it prints JSON starting with `{"query"`.
3. **From Minty** (or any tailnet device):
   ```sh
   curl -s 'https://nixos.taile9f484.ts.net:8888/search?q=nixos&format=json' | head -c 300
   ```
   Check: same JSON.

## Use it
1. **In the browser.** Search as usual. The tabs (General, Images, News, Videos and more) pick a category.
2. **As your browser's search engine (optional).** Your browser can add `https://nixos.taile9f484.ts.net:8888` as a search engine; the search address is `https://nixos.taile9f484.ts.net:8888/search?q=%s`. Works only while the device is on the tailnet.
3. **From an agent or script.** `GET /search?q=<words>&format=json`. Useful extra parameters (SearXNG's own): `categories=news`, `language=en`, `time_range=day|week|month|year`, `pageno=2`. Each result has `title`, `url` and `content` (the snippet). Hand the `url`s to [Crawl4AI](crawl4ai.md) to read the pages.

## Start, stop, restart
Each asks for your password.
```sh
pkexec systemctl restart searx.service
```
```sh
pkexec systemctl stop searx.service
```
```sh
pkexec systemctl start searx.service
```
Check:
```sh
systemctl is-active searx.service searx-init.service searxng-secret.service
```

## Health and logs
```sh
systemctl status searx.service --no-pager
```
```sh
journalctl -u searx.service -b -n 50 --no-pager
```
```sh
journalctl -u searx-init.service -u searxng-secret.service -b -n 20 --no-pager
```
```sh
curl -s http://127.0.0.1:8888/healthz
```
```sh
ss -ltn 'sport = :8888'
```
- `/healthz` printing `OK` means the server answers.
- `ss` should show it listening on `127.0.0.1:8888` only.

## Turn it on or off for good
The full deploy flow (staging, check, promote, Comin) is in [GitOps and deploys](gitops-and-deploys.md); `nixctl` is in [nixctl](nixctl.md).

Line in `hosts/nixos/default.nix`:
```
my.services.searxng.enable = true; # SearXNG: private search for agents, HTTPS on :8888 through Tailscale Serve, JSON on
```
1. ```sh
   cd /etc/nixos && git switch staging && git pull
   ```
2. Set `false` (or `true`), or `nixctl disable services/searxng` / `nixctl enable services/searxng`.
3. ```sh
   git commit -am "searxng: turn off" && git push
   ```
   Check: GitHub, Actions, `check` goes green.
4. Within about 60 s Comin switches. Check: `systemctl is-active searx.service`.

## Change its settings
- **Port:** `my.services.searxng.port` (default 8888). The Tailscale route in `modules/network/tailscale.nix` and the Homepage card use 8888 directly, so change them too.
- **Any SearXNG setting:** add it under `services.searx.settings` in `modules/services/searxng.nix`. It's merged over SearXNG's defaults. The list of settings is in SearXNG's docs (https://docs.searxng.org/admin/settings/index.html).
- **Engines:** `settings.engines` takes a list of `{ name = "..."; disabled = true; }` entries to turn engines on or off.
- **New secret key:** delete the file and restart; a new key is made. Nothing else uses the key, so nothing breaks.
  ```sh
  pkexec rm /var/lib/searxng-secret/env
  ```
  ```sh
  pkexec systemctl restart searxng-secret.service searx-init.service searx.service
  ```
- Flow: edit on `staging`, commit, push, wait for the check and Comin, then the `/healthz` line above.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Page won't load on this PC | Server down | `systemctl is-active searx.service` and the `journalctl` line above | `pkexec systemctl restart searx.service` |
| `searx-init` failed | Secret file missing or unreadable | `journalctl -u searxng-secret.service -u searx-init.service -b -n 20 --no-pager` | `pkexec systemctl restart searxng-secret.service searx-init.service searx.service` |
| `format=json` gives 403 Forbidden | JSON not in `search.formats` | `grep -n json modules/services/searxng.nix` | Put `json` back in `formats` and deploy |
| Few or no results | Search engines blocking or timing out | the engine errors shown on the results page, and the `journalctl` line | Wait, or turn the failing engine off in `settings.engines` |
| Page won't load from the phone or Minty | Device off the tailnet, or the Serve route missing | `tailscale serve status` on the desktop | Turn Tailscale on; restart `tailscale-serve.service` |

## Remove it
1. Set `my.services.searxng.enable = false` and deploy. The server and its Tailscale route go. In the same change, remove the SearXNG card from `modules/services/homepage.nix` (Homepage rule); otherwise it stays with a red dot.
2. What stays: `/var/lib/searxng-secret` (one small file). Nothing else is kept.
3. To get it back: set it to `true`.
4. To wipe for good: `pkexec rm -r /var/lib/searxng-secret`.

## Tested
Not test-run on the desktop yet. The module was checked on Dec 8, 2026 by building its systemd units from the pinned nixpkgs and by the repo's format and lint checks. The read-only commands above (status, logs, `/healthz`) are safe to try first.
