# Cassini hub (cassini-hub)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/cassini/cassini-hub/cassini-hub.nix` · **Last checked:** 2026-12-06

The Cassini hub is the one service the Cassini app on your phone talks to. It takes your typed chats, asks the [message router](message-router.md) whether the phone model or Flint should answer, keeps every chat in a `cassini` database, and handles sign-in (PIN or passkey).

## At a glance
| | |
|---|---|
| Address | `https://nixos.taile9f484.ts.net:8443` (tailnet only). The app's live connection is `wss://nixos.taile9f484.ts.net:8443/v1/ws` |
| Public address | `https://nixos.taile9f484.ts.net/.well-known/assetlinks.json` only (Tailscale Funnel on 443). Nothing else of the hub is public |
| Local port | `127.0.0.1:8093` (hub), `127.0.0.1:8097` (passkey file) |
| Unit | `cassini-hub.service`, `cassini-assetlinks.service`; helpers `tailscale-serve.service`, `tailscale-funnel.service` |
| Config | `modules/cassini/cassini-hub/cassini-hub.nix`, `hosts/nixos/default.nix` (on/off and passkey lines), `modules/network/tailscale.nix` (Serve and Funnel). The hub's code and `PROTOCOL.md` (every message the app and hub send) are in the [Cassini repo](https://github.com/riley1802/Cassini/tree/main/backend/hub) |
| Data | Postgres database `cassini` (called `jarvis` until Dec 2026, see [the move](cassini-move.md)) on the desktop's existing [Postgres](postgresql.md) (the same server [Immich](immich.md) uses), reached over the socket in `/run/postgresql` |
| Secrets | `secrets/cassini-hub-polystrata.age`: the hub's own PolyStrata key (agenix, root-only, handed to the hub as a credential) |

## How it's set up
Sources: `modules/cassini/cassini-hub/cassini-hub.nix`, Cassini's `backend/hub/` (`PROTOCOL.md`, `hub/*.py`, `assetlinks.py`, `chat.py`), `modules/network/tailscale.nix`, `hosts/nixos/default.nix`.

- **The code lives in the Cassini repo** (`backend/hub`), and only there (your pick, Dec 15 2026; Cassini is public, so fetching it needs no token). The module fetches it at one pinned commit (`rev` in `cassini-hub.nix`); `nix flake check` runs Cassini's hub tests at that same commit. A hub change is a Cassini PR, then a Nix-forge PR that moves the pin.
- The hub is a Python FastAPI program (`main.py` and the `hub/` folder) run by `cassini-hub.service` as the system user `cassini`. It listens on `127.0.0.1:8093` only.
- [Tailscale](tailscale.md) Serve publishes it on the tailnet as `https://nixos.taile9f484.ts.net:8443`. Only devices signed in to your tailnet can reach it, and every connection must sign in first.
- It may only talk to loopback (the router, Postgres) and tailnet addresses (PolyStrata on Minty). Everything else is blocked by the unit (`IPAddressDeny = any`). Memory is capped at 1 GB. It restarts itself 2 seconds after any exit (`Restart = always`).
- Database: `services.postgresql.ensureDatabases = [ "cassini" ]` with a `cassini` role. The hub signs in to Postgres as the `cassini` system user (peer auth, no password). Tables include `chats`, `messages`, `auth_pin`, `passkeys`, `auth_events`, `auth_sessions` (`hub/db.py`).
- Router: `http://127.0.0.1:8091` (`CASSINI_ROUTER_URL`), see [message router](message-router.md).
- **What the Dec 18 2026 pin added** (Cassini jobs 1-4 and 8, hub side): only the last 40 messages go to the model, with a `search_history` tool for older ones; a tool registry (Tasks, Schedule, web search, page reading, save memory, problems file, time) with Undo; Cassini's own files (`user.md`, `docs/agents/soul.md`, `opinions.md`, `health.md`) in the database with history; the 4 AM dreaming run (`CASSINI_DREAM_HOUR`, default 4, on the Auto model, skipped when Minty is off or busy); and the Health tab's tables, logging tools, day plan and check-ins (3 h without food, 2 h without water). No new Python packages and no new settings were needed in `cassini-hub.nix`: web search uses SearXNG on `127.0.0.1:8888`, and page reading uses Crawl4AI on `127.0.0.1:11235` by default.
- **Med history (Cassini PR #44, merged Dec 18 2026):** the app's Med sheet asks the hub for every med ever logged (`health.meds.get`, answered with `health.meds`): button, chat and Health Connect entries, newest first, one per name. It is read from the `health_log` table; no new table or migration.
- **Cards (Cassini PRs #50 and #51, Dec 19 2026).** The hub builds cards hourly from FreshRSS (`CASSINI_FRESHRSS_URL`, `_USER`, `_PASSWORD_FILE`, set by this module; the password is the `freshrss-api-password` secret) using the Auto model on Minty (`CASSINI_CARDS_MODEL`, check every `CASSINI_CARDS_WATCH_EVERY`, 60 s). Two database steps (13 and 14: the cards tables and the pop-up score) run when the hub starts. Until `secrets/freshrss-api-password.age` exists the hub cannot sign in to FreshRSS, so no cards are made; everything else works. See [Cassini cards](cassini-cards.md).
- **Live time (Cassini PR #52, Dec 19 2026).** Each live chat turn adds the current America/Chicago date and time, to the second, to the newest user message only. It is not stored, and the system prompt stays the same so the cached prompt is reused. Dreaming is not stamped.
- **`voice.text` (Cassini PRs #47 and #48, Dec 19 2026).** The app now turns speech into text on the phone (Moonshine) and sends the final text as `voice.text`: the hub answers it like a typed message and speaks the reply back on that device (`voice.say`). No audio reaches the hub, so desktop speech-to-text is not used by the new app. The old audio messages (`voice.start`, `voice.stop`, `voice.clip`) are still in the hub for apps that send audio (0.5.1 and older); Nemotron was removed on Dec 21, 2026, so they get `stt_down`.
- **One stuck model job can't hold the chat line (Cassini PR #46, Dec 18 2026).** The hub serves one model job at a time. A job whose stream from Minty goes quiet is now stopped after 120 s of silence, a chat after 600 s in all, and a tool after 90 s, with a message that says which and a line in `journalctl -u cassini-hub` (logger `jarvis.flint`). Settings, all optional: `CASSINI_FLINT_STALL_SECONDS`, `CASSINI_FLINT_JOB_SECONDS`, `CASSINI_FLINT_TOOL_SECONDS`. Before this, a quiet stream held every later message at "Queued, you're next" for the client's 600 s read timeout (seen Dec 18, about ten minutes).
- **Page reading needs a Crawl4AI token the hub does not have yet.** `CASSINI_CRAWL4AI_KEY_FILE` is not set, so the `read_webpage` tool answers "authentication required" until a key file is wired in. `web_search` works without it.
- **Cards on command (Cassini PRs #54 and #55, Dec 20 2026).** In chat, "make me a card about Rust" saves a request and the hub writes the card right after its reply, with the same Auto model as hourly cards: your unread FreshRSS items from the last 48 h that mention the topic first, and a web search if there are none. Web cards use search snippets only, because the hub has no Crawl4AI key (page reading is off). The card goes to the Cards tab; there is no pop-up. If a game is running on Minty, or Smart or Flint is loaded, nothing is called and the request waits (saved in Postgres, tried every minute, survives restarts); after `CASSINI_CARD_REQUEST_EXPIRY_HOURS` (default 12) the hub tells you it gave up. Undo on the reply cancels a waiting request or archives the card. One database step (15) runs when the hub starts. No new secrets and no new Python packages. PR #56 (Dec 20) fixed two things the first live run showed: a request that ends empty now says when SearXNG's engines are blocked, and chat no longer says a card is ready before it is written. PR #57 (Dec 21) makes a card asked for in chat match only on what the model is shown (title, feed name, first 800 characters).
- **Database changes run by themselves.** The hub applies its numbered migrations (`schema_steps` table) every time it starts, so a deploy that moves the pin migrates the `cassini` database on the restart. Check with `pkexec --user postgres psql -d cassini -c 'select max(step) from schema_steps'` (asks for your password).
- **Models:** [PolyStrata](polystrata.md) on Minty, `https://rileys-minty.taile9f484.ts.net:8090` (`polystrataUrl`), with the hub's own key. PolyStrata holds one model at a time. Each chat mode names its model (`modeModels`, your picks, Dec 15 2026): **Auto** and **Fast** Qwen3.6 (prose), **Smart** Qwen4, **Flint** Flint. A mode whose model isn't the loaded one shows **Loading model** while PolyStrata switches (read from PolyStrata's `/v1/status`, not guessed). An empty answer from PolyStrata shows as an error. In the code and the messages the model path is still called `flint` (`route: flint`, `flint.stage`); the `model` field says which model answered.
- Auto mode: when the router picks the phone, the phone model is `autoPhoneModel`, default `fast`.
- Sign-in (`hub/auth.py`): a 4-digit PIN, or a passkey. 10 wrong PINs in a row lock the PIN for 15 minutes. A sign-in lasts until the app closes; the app gets a resume token it keeps in memory only, and the hub forgets a token unused for 24 hours.
- Passkeys are on. `hosts/nixos/default.nix` sets `passkey.rpId = "nixos.taile9f484.ts.net"` and `passkey.appCertSha256` to the Cassini signing key's fingerprint (from [Cassini release and signing](cassini-release-and-signing.md)). The app id is `dev.riley.cassini` (option default).
- Because passkeys are on, `cassini-assetlinks.service` serves one file, `/.well-known/assetlinks.json`, on `127.0.0.1:8097`, and `tailscale-funnel.service` publishes only that port on public port 443. Android needs Google's servers to fetch that file before the app may use a passkey for the tailnet name. Before going public, `tailscale-funnel` checks that port 8097 really serves the file for `dev.riley.cassini`; if not, it turns Funnel off and fails.

## Hook it up
**The Cassini app (phone).**
1. Task: turn Tailscale on on the phone. Why: the hub is tailnet-only. Check: in the Tailscale app the desktop `nixos` shows as connected.
2. Task: open Cassini. It connects to `wss://nixos.taile9f484.ts.net:8443/v1/ws`. Why: that is the hub's only app address. Check: the hub sends a `ready` message; in the app this is the sign-in screen (the app's screens are not in this repo, so button names are not confirmed from the config).
3. Task: set the PIN the first time. While no PIN exists, the first app that connects over the tailnet may set one (`auth.pin.first`) and is signed in by it. After that the door is shut. Why: one PIN for one person. Check on the desktop:
```sh
journalctl -u cassini-hub.service -n 30 --no-pager
```
4. Task: add a passkey right after the PIN (signed in only). Why: the phone can then sign in with your fingerprint. It only works if the app was signed with the Cassini key and Google can fetch the public file. Check from the desktop that the file is public:
```sh
curl -s https://nixos.taile9f484.ts.net/.well-known/assetlinks.json
```
It must show `"package_name": "dev.riley.cassini"` and one SHA-256 fingerprint.

**Desktop or another device without a fingerprint reader:** sign in with the PIN.

**Other services it talks to.** PolyStrata on Minty (above), Postgres, and the router on `127.0.0.1:8091` (`POST /route`, 3 second timeout) for a mode left out of `modeModels` (none today). The hub never loads or unloads a model itself; PolyStrata loads the one a message names and unloads it when idle.

**Tailscale policy for Funnel.** Funnel also needs the "funnel" attribute for this machine in the tailnet policy (Tailscale admin console, in a web browser). Without it, `tailscale-funnel.service` fails with "Funnel isn't allowed for this machine yet". Where exactly to click in the admin console is not confirmed from the config.

## Use it
- **Chat:** type in the app (0.3.1 or later). Each chat has a switch: Auto (default), Fast, Smart or Flint, answered by the models above. Check: the app gets a `chat.ack` with `route: flint` and `model` naming the model.
- **Stages:** the app shows Queued, Starting, Server up, Loading model (only when PolyStrata has to switch models), Ready, Thinking, then the text. If Minty doesn't answer within 30 seconds, the app shows an error.
- **From a terminal (no app needed):** with a Cassini checkout on Minty or the desktop, nothing to install:
```sh
python3 backend/hub/chat.py
```
It asks for your PIN (not shown), then each line you type is one message; it prints each stage with its time and then the answer. `--mode smart` (or `fast`, `flint`) picks the mode; an empty line ends it. Check: a line `sent to qwen3.6-35b-a3b-ud-q3_k_m`, the stages, then `done (qwen3.6-35b-a3b-ud-q3_k_m)`.
- **Many devices:** every signed-in device gets every reply.
- **See Flint's state from the desktop:**
```sh
curl -s http://127.0.0.1:8093/v1/health
```
The answer has `"status": "ok"`, `"flint"` (one of `ready`, `asleep`, `loading`, `busy`, `unreachable`, `not_configured`, `unknown`) and `"up_since"`.

## Start, stop, restart
These ask for your password (you are in the `wheel` group).
```sh
sudo systemctl restart cassini-hub.service
```
```sh
sudo systemctl stop cassini-hub.service
```
```sh
sudo systemctl start cassini-hub.service
```
The passkey file has its own unit:
```sh
sudo systemctl restart cassini-assetlinks.service
```
Re-run the Funnel check (for example after you allowed Funnel in the tailnet policy):
```sh
sudo systemctl restart tailscale-funnel.service
```
A stop lasts until you start it again or reboot. Check after any of these:
```sh
systemctl is-active cassini-hub.service
```

## Health and logs
```sh
systemctl status cassini-hub.service --no-pager
```
```sh
curl -s http://127.0.0.1:8093/v1/health
```
Through the tailnet, the way the app reaches it:
```sh
curl -s https://nixos.taile9f484.ts.net:8443/v1/health
```
```sh
journalctl -u cassini-hub.service -n 50 --no-pager
```
Passkey file and Funnel:
```sh
systemctl status cassini-assetlinks.service --no-pager
```
```sh
curl -s http://127.0.0.1:8097/.well-known/assetlinks.json
```
```sh
journalctl -u cassini-assetlinks.service -n 20 --no-pager
```
```sh
systemctl status tailscale-funnel.service --no-pager
```
```sh
journalctl -u tailscale-funnel.service -b --no-pager
```
```sh
tailscale serve status
```
```sh
tailscale funnel status
```
Ports in use:
```sh
ss -ltn
```
Look for `127.0.0.1:8093` and `127.0.0.1:8097`. The nixctl shortcut for logs:
```sh
nixctl logs cassini-hub.service
```

## Turn it on or off for good
The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md).

The line is in `hosts/nixos/default.nix`: `my.cassini.cassini-hub.enable = true;`.

`nixctl enable` and `nixctl disable` do not work for this module. nixctl builds the option name from the file path, and for a module in its own folder (`modules/cassini/cassini-hub/cassini-hub.nix`) that gives `my.cassini.cassini-hub.cassini-hub`, which does not exist. For the same reason `nixctl map` lists `cassini/cassini-hub/cassini-hub` as `off` even while it runs. Edit the line by hand:

1. Task: go to the repo clone on branch `staging`. Why: changes deploy from `staging` through the check. Check: `git status` says "On branch staging".
```sh
cd /etc/nixos && git switch staging && git pull
```
2. Task: open the control panel file and change `true` to `false` (or back). Why: that one line turns the hub, the passkey file and Funnel on or off. In nano, save with Ctrl+O then Enter, quit with Ctrl+X. Check: `git diff` shows only that line.
```sh
nano hosts/nixos/default.nix
```
3. Task: commit and push. Why: `.github/workflows/check.yml` runs on the runner `nixos`, then `promote` fast-forwards `main`. Check: on github.com, repo Nix-forge, the Actions tab shows the run green.
```sh
git commit -am "cassini-hub: off" && git push
```
4. Task: wait about a minute. Why: Comin pulls `main` every 60 seconds and switches. Check:
```sh
systemctl is-active cassini-hub.service
```
To undo, `git revert` the commit on `staging` and push.

Warning from the module: any change to this module's database lines (`ensureDatabases`, `ensureUsers`) restarts Postgres, and Immich with it, for a few seconds.

## Change its settings
Set these in `hosts/nixos/default.nix` (same GitOps steps as above):

| Option | Now | What it does |
|---|---|---|
| `my.cassini.cassini-hub.modeModels` | Auto and Fast Qwen3.6, Smart Qwen4, Flint Flint | The PolyStrata model for each chat mode, e.g. `{ smart = "qwen4-35b-a3b-ista-iq3xxs-q8t-128k"; }` with the others. A mode left out goes back to the phone (Fast, Smart) or the router (Auto) |
| `my.cassini.cassini-hub.polystrataUrl` | `https://rileys-minty.taile9f484.ts.net:8090` | PolyStrata on Minty |
| `my.cassini.cassini-hub.polystrataKeyFile` | the agenix secret | The hub's own PolyStrata key. To replace it: from `/etc/nixos`, `AGENIX_RULES=secrets/secrets.nix agenix -e cassini-hub-polystrata.age` |
| `my.cassini.cassini-hub.autoPhoneModel` | `"fast"` | Phone model used when Auto picks the phone: `"fast"` or `"smart"` |
| `my.cassini.cassini-hub.passkey.rpId` | `"nixos.taile9f484.ts.net"` | Do not change: every passkey made under the old name breaks |
| `my.cassini.cassini-hub.passkey.appId` | `"dev.riley.cassini"` | Do not change: a new id is a new app and breaks its passkeys |
| `my.cassini.cassini-hub.passkey.appCertSha256` | Cassini key fingerprint | Empty list turns passkeys, the public file and Funnel off; only the PIN works |

The hub port 8093 and the file port 8097 are fixed in the module (8097 is read-only).

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| App can't connect at all | Tailscale off on the phone, hub down, or Serve route missing | `systemctl is-active cassini-hub.service` and `tailscale serve status` (look for `:8443`) | Turn Tailscale on; `sudo systemctl restart cassini-hub.service`; `sudo systemctl restart tailscale-serve.service` |
| App says the PIN is locked | 10 wrong PINs in a row | `journalctl -u cassini-hub.service -n 50 --no-pager` | Wait 15 minutes. Or clear the lock now: `sudo -u postgres psql -d cassini -c "UPDATE auth_pin SET failed = 0, locked_until = NULL WHERE id = 1;"` |
| Forgot the PIN | No reset command exists | none | From the code: with no row in `auth_pin`, the next app that connects may set a new PIN. `sudo -u postgres psql -d cassini -c "DELETE FROM auth_pin;"`, then open the app at once and set it (anyone on your tailnet who connects first could set it) |
| `passkey_off` | `appCertSha256` empty | `grep -n appCertSha256 /etc/nixos/hosts/nixos/default.nix` | Put the fingerprint line back |
| Passkey won't create or `passkey_failed` | App not signed with the Cassini key, or Google can't fetch the file | `curl -s https://nixos.taile9f484.ts.net/.well-known/assetlinks.json` and `journalctl -u tailscale-funnel.service -b --no-pager` | Install a release build signed by the Cassini runner; allow Funnel in the tailnet policy, then `sudo systemctl restart tailscale-funnel.service` |
| `tailscale-funnel` failed: "does not serve Cassini's passkey file" | `cassini-assetlinks` down or something else on 8097 | `curl -s http://127.0.0.1:8097/.well-known/assetlinks.json` | `sudo systemctl restart cassini-assetlinks.service`, then restart `tailscale-funnel.service` |
| "The router didn't answer, so Auto can't pick" | Router down or no model trained yet | `curl -s http://127.0.0.1:8091/health` | See [message router](message-router.md). Meanwhile set the chat to Fast, Smart or Flint |
| `unreachable`, "didn't answer within 30 s" | Minty off, asleep, off the tailnet, or PolyStrata stopped | `tailscale status`; on Minty `systemctl --user is-active polystrata` | Wake Minty; on Minty `systemctl --user restart polystrata` |
| "answered HTTP 401" | The hub's PolyStrata key is wrong or was changed on Minty | `journalctl -u cassini-hub.service -n 50 --no-pager` | Replace `secrets/cassini-hub-polystrata.age` with Minty's current key (Change its settings) |
| "gave an empty answer" | PolyStrata ended the request with no text (a context or memory limit) | on Minty `journalctl --user -u polystrata -n 30 --no-pager` | Start a new chat, or use another mode |
| Hub keeps restarting | Postgres down or a crash | `journalctl -u cassini-hub.service -n 100 --no-pager` and `systemctl is-active postgresql.service` | Fix Postgres first (`sudo systemctl restart postgresql.service`; this also restarts Immich briefly) |

## Remove it
1. Turn it off (section above). The hub, `cassini-assetlinks` and Funnel stop; `tailscale-funnel` turns Funnel off; the 8443 Serve route is switched off by `tailscale-serve`.
2. What stays: the `cassini` database in Postgres (chats, PIN, passkeys). Turning the module off does not drop it.
3. To delete the data for good (cannot be undone):
```sh
pkexec runuser -u postgres -- psql -c "DROP DATABASE cassini;"
```
4. To get it back: set the line to `true` again. With the database kept, your chats, PIN and passkeys come back as they were. The code itself stays in `modules/cassini/cassini-hub/`; deleting that folder removes the service from the repo.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
