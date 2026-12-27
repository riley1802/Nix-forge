# SearXNG

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/agents/searxng.nix` · **Last checked:** 2026-12-24

SearXNG is a private search engine you host yourself. It asks many search engines (Google, Bing, DuckDuckGo, Wikipedia and others) at once and merges the results, with no account and no search history. It's the search half of the local research tools you picked on Dec 8, 2026: agents search with SearXNG, then read the pages with [Crawl4AI](crawl4ai.md). You can use it in the browser too.

## At a glance
| | |
|---|---|
| Address | https://nixos.taile9f484.ts.net:8888 (tailnet only, no sign-in) |
| Local port | 127.0.0.1:8888 |
| Unit | `searx.service` (the server), `searx-init.service` (writes the settings file at start), `searxng-secret.service` (makes the secret key once) |
| Config | `modules/agents/searxng.nix` |
| Data | none kept. The settings file is rebuilt in `/run/searx` at every start |
| Secrets | `/var/lib/searxng-secret/env`: the secret key, made on this desktop, not in git. Nothing for you to paste |

## How it's set up
Sources: `modules/agents/searxng.nix`, `modules/system/overlays.nix`, `modules/network/tailscale.nix`, `modules/monitoring/homepage.nix`, `hosts/nixos/default.nix`.

- The stock NixOS module (`services.searx`). No container. The package is SearXNG `0-unstable-2026-12-23` (upstream commit `83df62b`): the nixpkgs-unstable package with a newer source, set in `modules/system/overlays.nix`. nixos-26.05's own package (`2026-05-16`) was from before SearXNG started making its requests look like a real browser (curl_cffi), and before the fall fixes for DuckDuckGo, Startpage, Google, Brave and Qwant. To bump it, the steps are in the comment there.
- It listens on `127.0.0.1:8888` only. Tailscale Serve gives HTTPS on 8888 of the tailnet name, with no sign-in: the tailnet is the lock, like FreshRSS. That's how Minty reaches it.
- JSON answers are on (`search.formats = [ html json ]`). SearXNG only serves HTML unless JSON is listed, so agents get JSON with `format=json`.
- Safe search is off (`safe_search = 0`), the image proxy is on (pictures load through SearXNG, so search engines' image hosts don't see your browser), and the limiter is off. The limiter is rate limiting for public servers; it needs Valkey and this one isn't public.
- Engines: the list in `searxng.nix` (`enginesOn`, `enginesOff`) is merged over SearXNG's own defaults (`use_default_settings`). It's set by hand because SearXNG's defaults left only DuckDuckGo, Brave and Startpage for web results, and all three refuse this desktop (see [Which engines work](#which-engines-work)).
- Each engine has a weight: the big indexes (Bing, Yandex, Seznam, Google CSE) count 2, Naver and Keenable 1.5, the small indexes 0.5. At the default of 1, the small ones put off-topic pages on top.
- `contact_url` is set to this repo's GitHub page. Wikipedia and Wikidata won't load without a contact (Wikimedia's User-Agent rule). It goes out in the User-Agent to Wikimedia (and OpenStreetMap). It isn't your email.
- Engine timeout is 6 s (SearXNG's default is 3 s), at most 12 s. Some small engines need longer.
- Everything else is SearXNG's own default settings.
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
my.agents.searxng.enable = true; # SearXNG: private search for agents, HTTPS on :8888 through Tailscale Serve, JSON on
```
1. ```sh
   cd /etc/nixos && git switch staging && git pull
   ```
2. Set `false` (or `true`), or `nixctl disable agents/searxng` / `nixctl enable agents/searxng`.
3. ```sh
   git commit -am "searxng: turn off" && git push
   ```
   Check: GitHub, Actions, `check` goes green.
4. Within about 60 s Comin switches. Check: `systemctl is-active searx.service`.

## Change its settings
- **Port:** `my.agents.searxng.port` (default 8888). Its Tailscale route and Homepage card (both in `searxng.nix`) use 8888 directly, so change them too.
- **Any SearXNG setting:** add it under `services.searx.settings` in `modules/agents/searxng.nix`. It's merged over SearXNG's defaults. The list of settings is in SearXNG's docs (https://docs.searxng.org/admin/settings/index.html).
- **Engines:** in `searxng.nix`, add a name to `enginesOn` (name = weight) to turn it on, or to `enginesOff` to turn it off. Names are SearXNG's (its `searx/settings.yml`). Test one engine before adding it; `engines=` asks only that engine:
  ```sh
  curl -s 'http://127.0.0.1:8888/search?q=saturn+rings&format=json&engines=bing' | head -c 400
  ```
  Check: `"results"` isn't empty and `"unresponsive_engines"` is `[]`.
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
| `format=json` gives 403 Forbidden | JSON not in `search.formats` | `grep -n json modules/agents/searxng.nix` | Put `json` back in `formats` and deploy |
| Few or no results | Search engines blocking or timing out | the `unresponsive_engines` list in the JSON answer, or the engine errors on the results page | "too many requests" or "access denied": SearXNG pauses that engine for 3 minutes and tries again; wait. Fails every time: test it alone (the `engines=` line under Change its settings), then move it to `enginesOff` |
| Google CSE in `unresponsive_engines` ("too many requests") | Google rate-limits this IP after about 75 searches close together; it stayed limited for at least 25 minutes in testing | the JSON answer | Wait; the other engines still answer |
| Wikipedia infobox missing, log says `requires general.contact_url` | `contact_url` removed | `grep -n contact_url modules/agents/searxng.nix` | Put it back |
| DuckDuckGo, Brave, Startpage, Mojeek or Qwant wanted | They refuse this desktop's IP | [Which engines work](#which-engines-work) | The options are listed there |
| Page won't load from the phone or Minty | Device off the tailnet, or the Serve route missing | `tailscale serve status` on the desktop | Turn Tailscale on; restart `tailscale-serve.service` |

## Remove it
1. Set `my.agents.searxng.enable = false` and deploy. The server goes, and so do its Tailscale route and its Homepage card (both are in `searxng.nix`). In the same change, remove its row from the services table in `docs/guides/homepage.md`.
2. What stays: `/var/lib/searxng-secret` (one small file). Nothing else is kept.
3. To get it back: set it to `true`.
4. To wipe for good: `pkexec rm -r /var/lib/searxng-secret`.

## Tested
**Dec 24, 2026, on the desktop.**

Before (the deployed `2026-05-16` package on SearXNG's default engines): 30 different searches in a row, `format=json`, on `127.0.0.1:8888`. **0 of 30 had any results.** Every search: Brave "too many requests", DuckDuckGo "CAPTCHA", Startpage "CAPTCHA". Wikipedia "too many requests" on 19 of 30. That's the Dec 24 Cassini search that came back with only Wikipedia, or with nothing.

After: the new package, run as a test copy on port 8899 with the exact settings file this module builds (only the port changed). Back-to-back searches, `format=json`:

| Run | Searches with results | Mean results | Mean time |
|---|---|---|---|
| 40 new searches | 40 of 40 | 127 | 1.5 s |
| then 70 more (40 + the first 30 again) | 70 of 70 | 112 | 1.0 s |

Searches each engine answered in the 70-search run, and its mean results per answer: Bing 70 (9.9), Yandex 70 (13.1), Keenable 70 (10), Naver 70 (10.8), Mwmbl 70 (29.8), Purili 70 (9.7), Fynd 70 (7.5), Rawweb 69 (8.6), Encyclosearch 61 (11.5), Seznam 55 (9.6: "too many requests" from search 41 on, after about 160 searches from this IP in 25 minutes). Google CSE gave 20 results a search for its first 75 searches (in earlier test runs the same evening), then "too many requests" for the rest of testing (still at 20:29, about 25 minutes later). Wikipedia and Wikidata answer as infoboxes.

The ranking was checked by hand: for "nixos flakes", "how many moons does jupiter have", "systemd timer vs cron" and "world cup 2026 results", the top five were on topic. Other tabs on the new package: news (Bing, Brave, Google News), images (Bing, Brave, Pinterest, Wikimedia, plus the six turned on here), videos (YouTube, Bing, Brave, Google, Dailymotion), IT (GitHub, StackOverflow, MDN, Docker Hub) and science (arXiv, PubMed, Semantic Scholar) all answered.

Also checked: the repo's nixfmt, statix and deadnix checks, and a build of the whole desktop system.

## Which engines work
Tested one at a time from this desktop on Dec 24, 2026, three searches each, then in the runs above.

**On, and answer:** Bing, Yandex, Seznam, Naver, Keenable, Mwmbl, Rawweb, Purili, Fynd, Encyclosearch, Google CSE (until Google's limit), Wikipedia, Wikidata. Images: Artic, Flickr, Openverse, Unsplash, Pexels, DeviantArt.

**Can't be made to work from here (off):**
- **DuckDuckGo, Brave (web), Startpage, Mojeek, Qwant:** they refuse this desktop's IP address. DuckDuckGo shows its "anomaly" bot page, Brave answers 429 or a CAPTCHA, Mojeek and Qwant say "automated", and Startpage says "Access Denied". A real Chrome from this desktop gets the same pages, so it isn't SearXNG. Through the PIA tunnel, Brave and Mojeek did answer. IP reputation services list this IP as an ordinary business line (not VPN, risk 0), so why these engines block it isn't known. It may lift by itself.
- **Google (plain):** "access denied" after 2 to 9 searches. Google CSE covers Google.
- **Quark:** CAPTCHA after 2 searches. **cl0q:** "too many requests" on most searches, and it only returns domain names.
- **Yahoo** (timeout), **Yep, Tusksearch, Authentic, Unobtanium** (HTTP errors), **Dogpile, Fireball, Zapmeta, Fastbot, Swisscows, Findborg, Luxxle, Searchmysite, Privacywall** (access denied or 429), **Baidu, Tiger, Startpagina, Searchzee** (SearXNG can't read their pages), **Sogou, Resulthunter, Reloado** (engine crash), **Gabanza** (bad certificate), **Kukei, Wikimini** (connection errors), **Vuhuv, Littlelayer, Searchrockit, Crowdview** (no results): broken in SearXNG `83df62b` or blocked here. All are off in SearXNG's defaults already.
- **Wiby, Avalw, Xonaly, 360search:** they answer but give mostly off-topic results (Avalw is a blog host, 360search gives Chinese pages). Left off.
- **Google Scholar** crashes, **openairedatasets'** API is gone (HTTP 405), the DuckDuckGo image, news and video engines time out every search. Turned off so searches don't wait on them.

**Getting DuckDuckGo, Brave, Startpage, Mojeek and Qwant back** needs one of these. Not done; each is your call:
1. Send just those engines through the PIA tunnel. SearXNG can only take a fixed source address, and PIA's changes on every reconnect, so it needs a small proxy service bound to the tunnel (for example microsocks). That's a new service, and it ties search to the torrent VPN.
2. Brave Search API: a Brave account and an API key (plans and limits: https://brave.com/search/api/). SearXNG has a `braveapi` engine for it. The key would go in the env file on this desktop, never in git or chat.
3. Wait and test again: the block may be temporary. Test with the `engines=` line under [Change its settings](#change-its-settings).
