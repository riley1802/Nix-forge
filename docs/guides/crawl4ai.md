# Crawl4AI

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/crawl4ai.nix` · **Last checked:** 2026-12-08

Crawl4AI opens a web page in a headless Chromium and hands it back as clean Markdown (or structured JSON), so an agent can read the page instead of raw HTML. It's the reading half of the local research tools you picked on Dec 8, 2026: agents search with [SearXNG](searxng.md), then read the result pages with Crawl4AI.

## At a glance
| | |
|---|---|
| Address | https://nixos.taile9f484.ts.net:11235 (tailnet only); playground at `/playground` |
| Local port | 127.0.0.1:11235 |
| Unit | `podman-crawl4ai.service` (the Podman container `crawl4ai`) |
| Config | `modules/services/crawl4ai.nix` |
| Image | `docker.io/unclecode/crawl4ai:0.9.6`, pinned by digest (`sha256:4603d7c4…`), about 2.3 GB |
| Data | none kept; the container is new at every start |
| Secrets | `/var/lib/crawl4ai/env` (root only, made on first start, not in git): `CRAWL4AI_API_TOKEN` |

## How it's set up
Sources: `modules/services/crawl4ai.nix`, `modules/services/podman.nix`, `modules/network/tailscale.nix`, `modules/services/homepage.nix`, `hosts/nixos/default.nix`.

- nixpkgs has no Crawl4AI package, so it runs as the project's own image in Podman (`virtualisation.oci-containers`), pinned by digest so a deploy never pulls a new version by surprise. 0.9.6 was the newest tag on Docker Hub on Dec 8, 2026 (published Nov 20, 2026).
- Published on `127.0.0.1:11235` only (the Podman module refuses anything else). Tailscale Serve gives HTTPS on 11235 of the tailnet name, so Minty can use it.
- The Cassini hub reaches it on `http://127.0.0.1:11235`. The hub's research job is part of the Cassini plans and isn't built yet; it will need the token.
- Token: since 0.9.0 Crawl4AI needs one. Every call except `GET /health` must send `Authorization: Bearer <token>`, and without a token the server refuses to listen outside its container. The unit makes a random token the first time it starts and keeps it after that.
- Left at Crawl4AI's safe defaults: hooks off, pages on private or internal addresses refused (so it can't be pointed at your other services), TLS checks on, no LLM key set (so the `llm` filter and LLM extraction don't work; everything else does).
- `--shm-size=1g`: Chromium needs more shared memory than Podman's 64 MB default.
- First start pulls about 2.3 GB, so the first deploy takes a while before the port answers. Later starts use the stored image.
- Homepage: a Crawl4AI card in the AI group, linking to the playground, with a status dot from `/health`.

## Hook it up
1. **Wait for the first start.**
   Check (no password needed):
   ```sh
   curl -s http://127.0.0.1:11235/health
   ```
   It prints JSON with a status once the image is pulled and the server is up.
2. **Copy the token (once).**
   Why: the playground and every agent call need it. This prints it; copy the part after `=`.
   ```sh
   pkexec cat /var/lib/crawl4ai/env
   ```
   Check: one line, `CRAWL4AI_API_TOKEN=` and 64 letters and digits.
3. **Try the playground.**
   On a tailnet device open https://nixos.taile9f484.ts.net:11235/playground, paste the token into the **API token** bar at the top and press **Set**.
   Check: a test crawl of `https://example.com` shows Markdown. If the body says `Authentication required`, the token didn't take (the banner can still say Success).
4. **Agents.** The overnight agent on Minty and the Cassini hub get the token when they're built (Minty timer PR and the Cassini plans). Nothing to do now.

## Use it
The main call agents use is `POST /md`: one page to Markdown.
```sh
TOKEN="$(pkexec sed -n 's/^CRAWL4AI_API_TOKEN=//p' /var/lib/crawl4ai/env)"
```
```sh
curl -s http://127.0.0.1:11235/md -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' -d '{"url": "https://nixos.org", "f": "fit"}' | head -c 800
```
Body fields (Crawl4AI's own):
- `url`: the page.
- `f`: `fit` (main content, the usual pick), `raw` (everything), `bm25` (only the parts that match `q`), `llm` (needs an LLM key; not set here).
- `q`: what you're looking for, used by `bm25`.
- `c`: `"0"` skip the cache, `"1"` use it.

Other calls: `POST /crawl` (several URLs, more options), `/screenshot` and `/pdf` (return an id you fetch from `/artifacts/{id}`). From Minty use `https://nixos.taile9f484.ts.net:11235` in place of `http://127.0.0.1:11235`.

## Start, stop, restart
Each asks for your password.
```sh
pkexec systemctl restart podman-crawl4ai.service
```
```sh
pkexec systemctl stop podman-crawl4ai.service
```
```sh
pkexec systemctl start podman-crawl4ai.service
```
Check:
```sh
systemctl is-active podman-crawl4ai.service
```

## Health and logs
```sh
systemctl status podman-crawl4ai.service --no-pager
```
```sh
journalctl -u podman-crawl4ai.service -b -n 50 --no-pager
```
```sh
curl -s http://127.0.0.1:11235/health
```
```sh
ss -ltn 'sport = :11235'
```
- `/health` answering means the server is up; it needs no token.
- `ss` should show it on `127.0.0.1:11235` only.
- The log line `no CRAWL4AI_API_TOKEN set; binding loopback only` means the token file was empty or missing at start (see Troubleshooting).

## Turn it on or off for good
The full deploy flow (staging, check, promote, Comin) is in [GitOps and deploys](gitops-and-deploys.md); `nixctl` is in [nixctl](nixctl.md).

Line in `hosts/nixos/default.nix`:
```
my.services.crawl4ai.enable = true; # Crawl4AI: web pages to Markdown for agents, Podman, HTTPS on :11235 through Tailscale Serve, token sign-in
```
1. ```sh
   cd /etc/nixos && git switch staging && git pull
   ```
2. Set `false` (or `true`), or `nixctl disable services/crawl4ai` / `nixctl enable services/crawl4ai`.
3. ```sh
   git commit -am "crawl4ai: turn off" && git push
   ```
   Check: GitHub, Actions, `check` goes green.
4. Within about 60 s Comin switches. Check: `systemctl is-active podman-crawl4ai.service`.

## Change its settings
- **Port:** `my.services.crawl4ai.port` (default 11235). The Tailscale route in `modules/network/tailscale.nix` and the Homepage card use 11235 directly, so change them too.
- **Newer version:** look up the new tag's digest on Docker Hub (`unclecode/crawl4ai`), put `<tag>@sha256:<digest>` in `image` in the module, and read Crawl4AI's release notes first: 0.9.0 changed the API on purpose.
- **New token:** delete the file and restart; a new token is made. Anything holding the old one (agents, the hub) needs the new one.
  ```sh
  pkexec rm /var/lib/crawl4ai/env
  ```
  ```sh
  pkexec systemctl restart podman-crawl4ai.service
  ```
- **Other switches** (Crawl4AI's own, off here on purpose): `CRAWL4AI_HOOKS_ENABLED`, `CRAWL4AI_ALLOW_INTERNAL_URLS`, `CRAWL4AI_ALLOW_INSECURE_TLS`. Each would go in `environment` in the module; turning them on weakens its safety, so ask first.
- Flow: edit on `staging`, commit, push, wait for the check and Comin, then the `/health` line above.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Nothing on 11235 right after the first deploy | Image still pulling (about 2.3 GB) | `journalctl -u podman-crawl4ai.service -b -n 20 --no-pager` | Wait; it starts by itself |
| `/health` works in the container but the port resets the connection | No token at start, so it listens inside the container only | log line `binding loopback only` | `pkexec rm /var/lib/crawl4ai/env` then `pkexec systemctl restart podman-crawl4ai.service` |
| `{"detail": "Authentication required"}` | Missing or wrong token | the `curl` call's `Authorization` header | Copy the token again (Hook it up, step 2) |
| A crawl of a `100.x` or `127.0.0.1` address is refused | Internal addresses blocked on purpose | the error body | Expected; it's for public web pages |
| Pages come back empty or Chromium crashes | Not enough shared memory, or the site blocks bots | the `journalctl` line | Check `--shm-size=1g` is still in the module; try `f: raw`; some sites can't be read |
| Page won't load from the phone or Minty | Device off the tailnet, or the Serve route missing | `tailscale serve status` on the desktop | Turn Tailscale on; restart `tailscale-serve.service` |

## Remove it
1. Set `my.services.crawl4ai.enable = false` and deploy. The container and its Tailscale route go. In the same change, remove the Crawl4AI card from `modules/services/homepage.nix` (Homepage rule); otherwise it stays with a red dot.
2. What stays: the token file in `/var/lib/crawl4ai` and the pulled image in Podman's storage (about 2.3 GB).
3. To get it back: set it to `true`. Same token, no new pull.
4. To wipe for good:
   ```sh
   pkexec podman rmi docker.io/unclecode/crawl4ai:0.9.6
   ```
   ```sh
   pkexec rm -r /var/lib/crawl4ai
   ```

## Tested
Not test-run on the desktop yet. The module was checked on Dec 8, 2026 by building its systemd unit from the pinned nixpkgs (it publishes only `127.0.0.1:11235`, reads the token file, and sets the 1 GB shared memory) and by the repo's format and lint checks. The image tag and digest were read from Docker Hub that day. The read-only commands above (status, logs, `/health`) are safe to try first.
