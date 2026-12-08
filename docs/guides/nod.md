# Nod

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/nod.nix` · **Last checked:** 2026-12-08

Nod is n8n Labs' open-source personal agent (a research preview), self-hosted here as a trial. Its draw is that it builds, tests and fixes n8n workflows in place, and it can run on a local model when Claude usage runs out.

## At a glance
| | |
|---|---|
| Address | https://nixos.taile9f484.ts.net:4310 (tailnet only) |
| Local port | 127.0.0.1:4310 |
| Unit | `nod-server.service` (runs the whole container stack); `nod-n8n-bridge.socket` (the bridge to n8n) |
| Bridge to n8n | Port 5690, Podman bridges only; Nod's n8n address `http://host.containers.internal:5690` |
| Config | `modules/services/nod.nix`; generated env file `/var/lib/nod-server/nod.env` |
| Data | Podman volumes named `nod_*`, and `/var/lib/nod-server` |
| Secrets | `/var/lib/nod-server/secrets.env` (root only; sign-in token, vault key, Postgres password). Optional model key file: `my.services.nod.model.keyFile` (not set) |

## How it's set up
Sources: `modules/services/nod.nix`, `modules/network/tailscale.nix`, `modules/services/podman.nix`, `README.md` (Nod section), `agent-skills/README.md`.

- Nod ships as a Docker Compose stack: the server, its own Postgres 17, a Docker API proxy, a Chromium browser, a command workspace and its firewall. This module runs that upstream compose file, pinned to Nod commit `f22e0b6a3dda` (Dec 4 2026), with `docker-compose` talking to Podman's Docker-compatible socket `/run/docker.sock`. Nod's Postgres is its own container; it is not the shared Postgres in [PostgreSQL](postgresql.md).
- Compose project name: `nod`. A small override file swaps two tmpfs options Podman rejects (`uid=`/`gid=`) for Podman's own `U` option.
- The first start builds Nod's three images on this PC. That takes tens of minutes and several GB of downloads. The unit counts as started at once; the page answers only after the build.
- Nod does not test Podman, and its own `setup.sh` wants a newer Docker API than Podman reports. So the module writes Nod's `.env` itself and skips that script. Running Nod on Podman is untested upstream.
- The server port is published on `127.0.0.1:4310` only (`NOD_BIND_ADDRESS`). Tailscale Serve gives HTTPS on 4310 of the tailnet name. `NOD_PUBLIC_URL` is `https://nixos.taile9f484.ts.net:4310`.
- Riley's picks: usage analytics off (`NOD_ANALYTICS_ENABLED=false`), feedback collector off, onboarding email signup off. Nothing goes to n8n's PostHog.
- Safety check ("trust check"): `NOD_TRUST_MODEL=selected`, so it uses whatever model is selected in Nod. Nothing goes to a cloud checker.
- Memory limits: server 2g, browser 3g, workspace 2g.
- **Model: not set in the config.** `my.services.nod.model.url`, `.name` and `.keyFile` are not set in `hosts/nixos/default.nix`, so they stay at their defaults (empty, empty, none). The model is added in Nod's own page instead (the plan in the module comment is Qwen4 on Minty).
- **n8n hookup (Riley's picks, Dec 8, 2026):** Nod's built-in n8n app, signed in with n8n's instance-level MCP access token (full tool access); every existing workflow switched on for MCP (workflows Nod creates are on by itself); a rule in Nod to ask first before it publishes, unpublishes, archives or runs a workflow; and a nightly export of every workflow, kept 30 nights ([n8n workflow export](n8n-export.md)). In the Nix config: the export and the bridge below; the token and the rule live in n8n's and Nod's own data.
- **The bridge to n8n (added Dec 8, 2026):** Nod's container can't use n8n's tailnet address: the connection timed out on Dec 8, because the firewall opens n8n's 5678 on `tailscale0` only and Nod's traffic comes in on a Podman bridge. So when n8n is on too, the module adds `nod-n8n-bridge` (systemd's socket proxy) on port 5690, which passes each connection to n8n on `127.0.0.1:5678`, and opens 5690 on Podman's bridges (`podman+`) only. The address to give Nod is `http://host.containers.internal:5690`. Any container on a Podman bridge can reach n8n there, not only Nod (n8n still asks for its login or a token); nothing on the LAN or tailnet gets 5690. The rule is written for the iptables firewall (the module refuses to build with `networking.nftables.enable`).
- **What Nod can and can't do in n8n:** read, create and edit workflows; edits stay a draft until published, so the published version keeps running. Publish, unpublish, archive and run are possible with this token, which is why the ask-first rule exists. n8n's MCP has no permanent delete (archive is undoable in n8n). Saved credentials can be listed, not read.
- Secrets: the first start makes the sign-in token, the vault key and the Postgres password (the same way Nod's `setup.sh` would) in `/var/lib/nod-server/secrets.env`, mode root only, and never changes them. The vault key encrypts the sign-ins Nod stores; losing that file loses them.
- Each start rebuilds `/var/lib/nod-server/nod.env` from the settings above plus `secrets.env` (plus the model key when `keyFile` is set).
- Needs `services/podman` and `network/tailscale` on.
- The `agent-skills/` folder has `nod-memory-import.md` (facts about Riley in Nod's Settings, Memory, Import format). Nothing loads it automatically yet.

## Hook it up
1. **Get the sign-in token.**
   Why: Nod's page opens only with its server token.
   ```sh
   nod-token
   ```
   It asks for your password (pkexec) and prints the token.
   Check: a long hex string prints.
2. **Open Nod.**
   On a tailnet device open https://nixos.taile9f484.ts.net:4310 (or http://127.0.0.1:4310 on this PC) and paste the token.
   Check: Nod's main page loads. If it doesn't answer yet on a first start, the images are still building (see Health and logs).
3. **Add a model.**
   Why: with no model set in the config, Nod can't do anything until one is added.
   Either add an OpenAI-compatible server in Nod's own page (its model settings), or wire it in the config (see Change its settings). The address must be reachable from inside Nod's container, so use a tailnet name, not `localhost`.
   Check: the model connection no longer shows as needing attention.
4. **Turn on n8n's MCP.**
   Why: Nod talks to n8n through it.
   In n8n (https://nixos.taile9f484.ts.net:5678): Settings, Instance level MCP, Enable MCP access.
   Check: the page shows MCP status as Enabled.
5. **Connect Nod with the token.** (Secret: open the paste box in Nod first, then copy the token, then paste.)
   Why: this connects Nod's built-in n8n app.
   In Nod: Apps, n8n. In "Your n8n address" type `http://host.containers.internal:5690` (the bridge; `localhost` inside Nod's container is the container itself, and the tailnet address times out). Open "Use an access token instead" before anything else: with the token box empty, "Connect n8n" starts a browser sign-in that just shows Connecting… and fails, because n8n's sign-in page address is `127.0.0.1`. Close that box if it's stuck.
   Then in n8n: Settings, Instance level MCP, Connection details, the "Connect your client" row, Connect. In the "Connect a client" box pick the API key tab and copy the Access token. If it shows as stars (already viewed), the rotate button next to it makes a new one and revokes the old. Ignore the Server URL there (`127.0.0.1`); it's for programs on the desktop itself.
   Paste it into "MCP access token" in Nod, then Connect n8n.
   Check: Nod's n8n app shows as connected. If it says "Request timed out", run the bridge check under Health and logs.
6. **Switch every workflow on for MCP.**
   Why: n8n hides each workflow from MCP until it's switched on; Riley picked all of them.
   In n8n: Settings, Instance level MCP, Workflows exposed, Enable workflows. Pick every workflow in the list, then Enable. (The dialog's note says only published workflows with a webhook, form, schedule or chat trigger can be enabled; n8n 2.34.6's server lists every non-archived workflow you can edit, so the list may show more than that note says.)
   Check: Workflows exposed shows the same count as your workflow list, and Nod lists your workflows when asked.
7. **Give Nod the ask-first rule.**
   Why: the token lets Nod publish, unpublish, archive and run; this rule makes it ask you first.
   In a Nod chat, send:
   ```
   Rule for n8n: always ask me first, and wait for my yes, before you publish, unpublish, archive or run any workflow. Editing drafts and creating new workflows is fine without asking.
   ```
   Check: Nod confirms the rule (it keeps rules under its own rules list).
8. **Import who you are (optional).**
   In Nod: Settings, Memory, Import, and paste the contents of `agent-skills/nod-memory-import.md`.

## Use it
1. Open Nod, start a chat, and ask for what you want, for example a workflow change in n8n.
2. Check: Nod reports what it did; open n8n and look at the workflow it touched.
3. Menu names inside Nod are Nod's own and are not confirmed from the config beyond Apps, n8n and Settings, Memory, Import (named in the module and `agent-skills/README.md`).

## Start, stop, restart
Each asks for your password.
```sh
pkexec systemctl restart nod-server.service
```
```sh
pkexec systemctl stop nod-server.service
```
```sh
pkexec systemctl start nod-server.service
```
Stopping runs `docker-compose down`: the containers and networks go, the volumes (Nod's data) stay. Stopping can take up to 3 minutes (`TimeoutStopSec=180`).
Check:
```sh
systemctl is-active nod-server.service
```

## Health and logs
```sh
systemctl status nod-server.service --no-pager
```
```sh
journalctl -u nod-server.service -b -n 80 --no-pager
```
```sh
nixctl logs nod-server
```
```sh
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:4310/
```
```sh
ss -ltn 'sport = :4310'
```
```sh
podman --remote --url unix:///run/podman/podman.sock ps --filter label=com.docker.compose.project=nod
```
- The unit runs `docker-compose up` attached, so every container's log lines (and the first image build's progress) are in the unit's journal.
- `curl` printing a 2xx or 3xx code means the server answers. `000` means nothing listens yet (still building, or crashed).
- The `podman ps` line lists the stack's containers (your user is in the `podman` group, which can use the root Podman socket). If the filter shows nothing, drop the `--filter` part and look for names starting with `nod`.
- On failure the unit restarts itself after 60 seconds.

The bridge to n8n, from inside Nod's server container (`nod-server-1`; if the name differs, the `podman ps` line above shows it):
```sh
podman --remote --url unix:///run/podman/podman.sock exec nod-server-1 node -e "fetch('http://host.containers.internal:5690/mcp-server/http',{signal:AbortSignal.timeout(8000)}).then(r=>console.log(r.status),e=>console.log('error',e.name,e.cause?.code??''))"
```
```sh
systemctl status nod-n8n-bridge.socket --no-pager
```
- A number (like `401`) means Nod's container reaches n8n through the bridge; 401 is n8n asking for the token. `error TimeoutError` means the connection is still dropped. `ENOTFOUND` means the container can't resolve `host.containers.internal`: try the same line with `http://100.84.132.3:5690` (the desktop's tailnet IP, which also comes in on the Podman bridge), and if that gives a number, use that address in Nod.
- The socket should be `active (listening)` on `0.0.0.0:5690`. The bridge's service itself starts on the first connection and stops after 10 idle minutes, so `inactive` there is normal.

## Turn it on or off for good
The full deploy flow (staging, check, promote, Comin) is in [GitOps and deploys](gitops-and-deploys.md); `nixctl` is in [nixctl](nixctl.md).

Line in `hosts/nixos/default.nix`:
```
my.services.nod.enable = true; # Nod: n8n Labs' personal agent, HTTPS on :4310 through Tailscale Serve, analytics off
```
1. ```sh
   cd /etc/nixos && git switch staging && git pull
   ```
2. Set it to `false` (or `true`), or `nixctl disable services/nod` / `nixctl enable services/nod`.
3. ```sh
   git commit -am "nod: turn off" && git push
   ```
   Check: GitHub, Actions, `check` goes green.
4. Within about 60 s Comin switches. Check: `systemctl is-active nod-server.service`.

## Change its settings
Options in `hosts/nixos/default.nix` (none set today except `enable`):
```
my.services.nod.port = 4310;
my.services.nod.model.url = "https://SERVER:PORT/v1";   # OpenAI-compatible server, reachable from the container
my.services.nod.model.name = "MODEL-ID";                # empty: Nod picks from the server's list
my.services.nod.model.keyFile = config.age.secrets.NAME.path;  # an agenix secret with the API key
```
The module's own example URL is `http://rileys-minty.taile9f484.ts.net:8080/v1`; use the real address of the model server you want. Setting `model.url` makes the module write `LLM_PROVIDER=compatible` and `OPENAI_COMPATIBLE_BASE_URL`. Other settings (analytics, memory limits) are in the `settings` block in `modules/services/nod.nix`. Flow: edit on `staging`, commit, push, wait for the check and Comin. The new env file is written at the next start; check with `systemctl is-active nod-server.service`, then look at the model status in Nod's page.

Updating Nod: change `rev` (and its `hash`) in the module. A new commit gets new image tags, so the next start builds fresh images (tens of minutes again).

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Page doesn't answer right after enabling or an update | Images still building | `journalctl -u nod-server.service -b -n 80 --no-pager` | Wait for the build to finish |
| Unit keeps restarting | A container fails under Podman | `nixctl logs nod-server` | Read the first error; Podman-specific option errors (like `unknown mount option`) need a change in the compose override in the module |
| `nod-server` won't start at all | Podman socket down | `systemctl is-active podman.socket` | `pkexec systemctl start podman.socket`; see [Portainer and Podman](portainer-and-podman.md) |
| Token rejected | Wrong or old token copied | `nod-token` | Paste the token it prints now |
| Model shows "needs attention" | No model set, or the server unreachable from the container | `grep -n model /etc/nixos/hosts/nixos/default.nix` | Add the model in Nod's page or set `my.services.nod.model.url` |
| n8n app shows Connecting… forever | Token box left empty, so Nod tries a browser sign-in that can't finish | none | Close the box, open "Use an access token instead", paste the token |
| n8n app: "Request timed out" | Nod's container can't reach n8n (tailnet or `localhost` address, or the bridge down) | The bridge check under Health and logs | Use `http://host.containers.internal:5690`; if the socket isn't listening, `pkexec systemctl restart nod-n8n-bridge.socket` |
| n8n app: token rejected | The token was rotated or mistyped | n8n: Instance level MCP, Connect your client, API key | Rotate, copy the new one, paste again |
| Nod can't see a workflow | That workflow isn't switched on for MCP | n8n: Settings, Instance level MCP, Workflows exposed | Enable workflows, pick it |
| Nod broke a workflow | A bad edit | n8n's version history (last 24 hours) | Restore there, or from the nightly export: [n8n workflow export](n8n-export.md) |
| Nod published or ran something without asking | The ask-first rule is missing | Nod's rules list | Send the rule in step 7 again |

## Remove it
1. Set `my.services.nod.enable = false` and deploy. The stack stops, containers and networks go, the Tailscale route on 4310 goes.
2. What stays: the Podman volumes `nod_*` (Nod's Postgres and other data), the built images, and `/var/lib/nod-server` (including `secrets.env`). Nothing deletes them.
3. To get it back: set it to `true` again. It reuses the same volumes and secrets.
4. To wipe it for good (root, cannot be undone): remove the `nod_*` volumes with Podman (`pkexec podman volume ls`, then `pkexec podman volume rm NAME`) and delete `/var/lib/nod-server`. Losing `secrets.env` loses every sign-in Nod stored.

## Tested
The n8n hookup was tested on the desktop on Dec 8, 2026:
- The bridge check under Health and logs, run from inside `nod-server-1`, printed `401` (n8n reached, asking for the token). Before the bridge, the same check to the tailnet address ended in `TimeoutError`.
- Hook it up steps 4 to 7 done in that order. Nod's n8n app showed as connected with `http://host.containers.internal:5690` and the access token.
- Asked to list workflows, Nod listed all 6 (five Homelab workflows plus `test`); n8n's own list also shows 6.
- Asked to add a Manual Trigger and a Set node (`hello` = `from Nod`) to `test` as a draft, Nod did it without publishing or running it. Riley checked in n8n: both nodes are there and `test` is still inactive.

Not test-run: the rest of the commands above. Riley asked on Dec 6, 2026 to skip running each command, so they come from the config. The read-only ones (status, logs, health checks) are safe to try first.
