# n8n

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/n8n.nix` · **Last checked:** 2026-12-06

n8n is the workflow automation editor: you build workflows out of boxes ("nodes") that fetch, transform and send data. On this desktop it runs the Ask My Homelab workflow behind the Discord bot, reads the status pages, and is what Nod builds workflows in.

## At a glance
| | |
|---|---|
| Address | https://nixos.taile9f484.ts.net:5678 (tailnet only) |
| Local port | 127.0.0.1:5678 (open it on this PC as http://127.0.0.1:5678) |
| Unit | `n8n.service` |
| Config | `modules/services/n8n.nix`, on/off line in `hosts/nixos/default.nix` |
| Data | under `/var/lib/private` (n8n runs as a systemd DynamicUser; see `modules/infra/backup.nix`). The exact subfolder is not set in this repo |
| Secrets | none in this repo. Credentials you save inside n8n live in n8n's own data |

## How it's set up
Sources: `modules/services/n8n.nix`, `modules/network/tailscale.nix`, `README.md` (n8n section), `modules/services/homelab-ask-bot.nix`, `modules/services/status-pages.nix`.

- Version: n8n 2.34.6 from nixos-26.05. The module copies that package and adds a hard link from every `*.schema.js` to a matching `*.ts` file, because n8n's MCP part only reads `*.ts` files and the Nix package deletes them. Without this, node definitions such as Postgres disappear from n8n's MCP server. Nothing is rebuilt; it is the same n8n.
- The process listens on `127.0.0.1:5678` only (`N8N_LISTEN_ADDRESS`, `N8N_PORT`).
- Tailscale Serve gives HTTPS on port 5678 of the tailnet name and forwards to `127.0.0.1:5678`. The firewall accepts 5678 on `tailscale0` only, so the home Wi-Fi and the VPN cannot reach it. `openFirewall` stays false.
- `N8N_HOST` is `nixos.taile9f484.ts.net`, `N8N_PROTOCOL` is `https`, `N8N_PROXY_HOPS` is 1 (Tailscale Serve is one proxy).
- Webhook base: `N8N_WEBHOOK_URL = https://nixos.taile9f484.ts.net:5678/`. So webhook URLs n8n shows you are tailnet URLs. Anything outside your tailnet cannot call them.
- Editor base URL: `N8N_EDITOR_BASE_URL = http://127.0.0.1:5678/`. This is on purpose: Spotify only allows plain HTTP sign-in redirects to `127.0.0.1`, so OAuth sign-ins (Spotify and others) must be started from a browser on this PC.
- `N8N_SECURE_COOKIE = false`, so signing in at `http://127.0.0.1:5678` works. With the secure flag on, the browser would drop the sign-in cookie on plain HTTP.
- No database type is set, so n8n uses its own built-in default store in its data folder. Which store that is, is not confirmed from the config.
- Needs `network/tailscale` on (the module refuses to build without it).

## Hook it up
1. **Open the editor.**
   Why: everything in n8n is done in the web page.
   On this PC open http://127.0.0.1:5678. On another tailnet device (phone, Minty) open https://nixos.taile9f484.ts.net:5678. The device must be signed in to Tailscale.
   Check: the n8n sign-in page or editor loads. The first-visit owner sign-up flow is n8n's own and not confirmed from the config.
2. **Sign in to an OAuth service (Spotify, Google and so on).**
   Why: the OAuth redirect address is built from `http://127.0.0.1:5678/`, which only works in a browser on this PC.
   In n8n's left sidebar, open Credentials (the key icon), add or open the credential, and press its sign-in button from Chrome on the desktop.
   Check: the credential shows as connected. If you started it from the phone, the redirect fails; redo it on the desktop.
3. **Discord bot (Ask My Homelab).**
   Why: `homelab-ask-bot.service` ([homelab-ask-bot](homelab-ask-bot.md)) forwards your Discord DMs to n8n and posts the answer back.
   The bot calls `http://127.0.0.1:5678/webhook/ask-homelab` and sends a shared key in the `X-Ask-Key` header. The key file is `~/.config/homelab-ask-bot/ask-key`; the workflow's webhook node must check that same key. The workflow itself is stored in n8n, not in this repo.
   Check: in a terminal run `homelab-ask-bot --ask "is everything up?"` (it calls the webhook without Discord).
4. **Status pages for monitoring workflows.**
   Why: `modules/services/status-pages.nix` gives n8n two read-only pages on this PC.
   Use `http://127.0.0.1:9100/metrics` (node exporter: disk, failed services, NixOS build id) and `http://127.0.0.1:19531` (journal gateway: recent log lines) in an HTTP Request node.
   Check: the HTTP Request node's test run returns text.
5. **FreshRSS items.**
   Why: the FreshRSS module keeps its API on so n8n can pull items. See [FreshRSS](freshrss.md) for the API password.
6. **Nod.**
   Why: Nod builds and fixes workflows through n8n's instance-level MCP server.
   Riley's picks (Dec 8, 2026): access token, every workflow switched on for MCP, Nod asks before it publishes, unpublishes, archives or runs a workflow, and a nightly export as the safety net. The steps are in [Nod](nod.md), Hook it up, steps 4 to 7. The export is in [n8n workflow export](n8n-export.md). Nod reaches n8n through a bridge on port 5690 (`http://host.containers.internal:5690`, Podman bridges only) that the Nod module adds, because n8n's own 5678 is open on the tailnet only and Nod's container comes in on a Podman bridge.

## Use it
1. **Build a workflow.** Open the editor, press the button to create a workflow, add a trigger node (webhook, schedule, manual), add more nodes, then save.
   Check: the workflow appears in the Overview list.
2. **Turn a workflow on.** Use the Active (publish) switch at the top of the workflow. Exact label depends on the n8n version and is not confirmed from the config.
   Check: Executions (left sidebar) shows runs after the trigger fires.
3. **See what happened in a run.** Open Executions, click a run, and read each node's input and output.
4. **Build workflows with Claude.** Riley's `n8n-workflow-builder` skill writes paste-ready workflow JSON; paste it on an empty canvas with Ctrl+V.

## Start, stop, restart
Each asks for your password (sudo).
```sh
sudo systemctl restart n8n.service
```
```sh
sudo systemctl stop n8n.service
```
```sh
sudo systemctl start n8n.service
```
Check after any of them:
```sh
systemctl is-active n8n.service
```
`active` means it is running. Stopping n8n also stops the Discord bot's answers and any scheduled workflow.

## Health and logs
```sh
systemctl status n8n.service --no-pager
```
```sh
journalctl -u n8n.service -b -n 50 --no-pager
```
```sh
nixctl logs n8n
```
```sh
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:5678/
```
```sh
curl -s http://127.0.0.1:5678/healthz
```
```sh
ss -ltn 'sport = :5678'
```
- `curl` printing `200` means the editor answers on this PC. `/healthz` is n8n's own health page (not set in the config); it answers `{"status":"ok"}` when healthy.
- `ss` shows `127.0.0.1:5678` and the tailnet addresses (Tailscale Serve's side).
- Logs are also in [Grafana](grafana.md) ([Loki](loki.md)): Explore, Loki, query `{unit="n8n.service"}`.

## Turn it on or off for good
The full deploy flow (staging, check, promote, Comin) is in [GitOps and deploys](gitops-and-deploys.md); `nixctl` is in [nixctl](nixctl.md).

The line is in `hosts/nixos/default.nix`:
```
my.services.n8n.enable = true; # n8n: workflow automation editor on port 5678
```
1. Open the repo on the staging branch.
   ```sh
   cd /etc/nixos && git switch staging && git pull
   ```
   Check: `git status` says `On branch staging`.
2. Change `true` to `false` (or back), or run `nixctl disable services/n8n` (that deletes the line; `nixctl enable services/n8n` puts it back).
3. Commit and push.
   ```sh
   git commit -am "n8n: turn off" && git push
   ```
   Check: on GitHub, Actions, the `check` run for your commit goes green and `main` moves to it.
4. Comin switches the desktop within about 60 seconds.
   Check: `systemctl is-active n8n.service` prints `inactive` (off) or `active` (on).

Turning n8n off also breaks the Discord bot (it waits for `n8n.service`) and Nod's n8n app. The Tailscale route on 5678 is removed automatically.

## Change its settings
All settings are the `environment` block in `modules/services/n8n.nix` (n8n's environment variables, see https://docs.n8n.io/hosting/configuration/environment-variables/). Same flow as above: edit on `staging`, commit, push, wait for the check and Comin, then check with `systemctl is-active n8n.service` and the `curl` line above. Do not change `N8N_EDITOR_BASE_URL` away from `127.0.0.1` unless you no longer need Spotify sign-in. Changing the port means changing it in `modules/network/tailscale.nix` and the firewall line too.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Page won't load from the phone | Phone not on the tailnet, or Tailscale Serve route missing ([Tailscale](tailscale.md)) | `systemctl status tailscale-serve.service --no-pager` | Turn Tailscale on on the phone; `sudo systemctl restart tailscale-serve.service` |
| Page won't load anywhere | n8n stopped or crashed | `systemctl is-active n8n.service`, then `nixctl logs n8n` | Read the last error; `sudo systemctl restart n8n.service` |
| Spotify/Google sign-in fails with a redirect error | Sign-in started from another device | none | Start the sign-in from Chrome on this PC at http://127.0.0.1:5678 |
| Signed in at 127.0.0.1 but get logged out at once | Secure cookie turned on | `grep -n SECURE_COOKIE /etc/nixos/modules/services/n8n.nix` | Keep `N8N_SECURE_COOKIE = false` |
| Discord bot answers nothing | Workflow not active, wrong key, or n8n down | `homelab-ask-bot --ask "test"` and `journalctl -u homelab-ask-bot.service -b -n 30 --no-pager` | Activate the workflow; make its webhook key match `~/.config/homelab-ask-bot/ask-key` |
| Nod or an MCP client can't see the Postgres node | The schema hard links are missing | `nixctl logs n8n` | Keep the `mcpNodeTypes` package in the module; it is what adds them |

## Remove it
1. Turn it off as above (`my.services.n8n.enable = false`). The service, its firewall port and its Tailscale route go away.
2. What stays: n8n's data folder under `/var/lib/private` (workflows, credentials, run history). Nothing deletes it.
3. To get it back: set the line to `true` again. n8n starts with the same data.
4. To wipe it for good, delete n8n's folder under `/var/lib/private` by hand (root only). That loses every workflow and credential. The nightly copies in [n8n workflow export](n8n-export.md) keep the workflows (not the credentials) unless you delete those too.

## Tested
The Nod hookup (step 6 above) was tested on Dec 8, 2026: Nod listed all 6 workflows and added two nodes to the `test` workflow as a draft, unpublished and not run, checked in n8n. Details are in [Nod](nod.md), Tested.

Otherwise not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
