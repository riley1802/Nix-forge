# Cassini hub (jarvis-hub)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/jarvis-hub/jarvis-hub.nix` · **Last checked:** 2026-12-06

The Cassini hub is the one service the Cassini app on your phone talks to. It takes your typed chats, asks the [message router](message-router.md) whether the phone model or Flint should answer, keeps every chat in a `jarvis` database, and handles sign-in (PIN or passkey).

## At a glance
| | |
|---|---|
| Address | `https://nixos.taile9f484.ts.net:8443` (tailnet only). The app's live connection is `wss://nixos.taile9f484.ts.net:8443/v1/ws` |
| Public address | `https://nixos.taile9f484.ts.net/.well-known/assetlinks.json` only (Tailscale Funnel on 443). Nothing else of the hub is public |
| Local port | `127.0.0.1:8093` (hub), `127.0.0.1:8097` (passkey file) |
| Unit | `jarvis-hub.service`, `cassini-assetlinks.service`; helpers `tailscale-serve.service`, `tailscale-funnel.service` |
| Config | `modules/services/jarvis-hub/jarvis-hub.nix`, `hosts/nixos/default.nix` (on/off and passkey lines), `modules/network/tailscale.nix` (Serve and Funnel), `modules/services/jarvis-hub/PROTOCOL.md` (every message the app and hub send) |
| Data | Postgres database `jarvis` on the desktop's existing [Postgres](postgresql.md) (the same server [Immich](immich.md) uses), reached over the socket in `/run/postgresql` |
| Secrets | None in use now. `flintKeyFile` (Flint's API key, an agenix secret) is not set |

## How it's set up
Sources: `modules/services/jarvis-hub/jarvis-hub.nix`, `modules/services/jarvis-hub/PROTOCOL.md`, `modules/services/jarvis-hub/hub/*.py`, `modules/services/jarvis-hub/assetlinks.py`, `modules/network/tailscale.nix`, `hosts/nixos/default.nix`.

- The hub is a Python FastAPI program (`main.py` and the `hub/` folder) run by `jarvis-hub.service` as the system user `jarvis`. It listens on `127.0.0.1:8093` only.
- [Tailscale](tailscale.md) Serve publishes it on the tailnet as `https://nixos.taile9f484.ts.net:8443`. Only devices signed in to your tailnet can reach it, and every connection must sign in first.
- It may only talk to loopback (the router, Postgres) and tailnet addresses (Flint on Minty). Everything else is blocked by the unit (`IPAddressDeny = any`). Memory is capped at 1 GB. It restarts itself 2 seconds after any exit (`Restart = always`).
- Database: `services.postgresql.ensureDatabases = [ "jarvis" ]` with a `jarvis` role. The hub signs in to Postgres as the `jarvis` system user (peer auth, no password). Tables include `chats`, `messages`, `auth_pin`, `passkeys`, `auth_events`, `auth_sessions` (`hub/db.py`).
- Router: `http://127.0.0.1:8091` (`JARVIS_ROUTER_URL`), see [message router](message-router.md).
- Flint: `flintUrl` is not set in `hosts/nixos/default.nix`, so it is empty. The hub runs, reports Flint as `not_configured`, and a message sent to Flint gets the error "Flint's address on Minty isn't set in the hub yet."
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
journalctl -u jarvis-hub.service -n 30 --no-pager
```
4. Task: add a passkey right after the PIN (signed in only). Why: the phone can then sign in with your fingerprint. It only works if the app was signed with the Cassini key and Google can fetch the public file. Check from the desktop that the file is public:
```sh
curl -s https://nixos.taile9f484.ts.net/.well-known/assetlinks.json
```
It must show `"package_name": "dev.riley.cassini"` and one SHA-256 fingerprint.

**Desktop or another device without a fingerprint reader:** sign in with the PIN.

**Other services it talks to.** The router on `127.0.0.1:8091` (`POST /route`, 3 second timeout), Postgres, and Flint's llama-server on Minty when `flintUrl` is set. The hub never starts or stops Flint; Minty's llama-server unloads Flint after 20 idle minutes and a chat wakes it.

**Tailscale policy for Funnel.** Funnel also needs the "funnel" attribute for this machine in the tailnet policy (Tailscale admin console, in a web browser). Without it, `tailscale-funnel.service` fails with "Funnel isn't allowed for this machine yet". Where exactly to click in the admin console is not confirmed from the config.

## Use it
- **Chat:** type in the app. Each chat has a switch: Auto (default; the router picks), Fast, Smart (the phone's models) or Flint. Check: the app gets a `chat.ack` saying where the message went (`route` is `phone` or `flint`).
- **Flint's stages:** for Flint answers the app shows Queued, Starting, Server up, Loading model, Ready, Thinking, then the text. If Minty doesn't answer within 30 seconds, the app shows an error.
- **Many devices:** every signed-in device gets every reply.
- **See Flint's state from the desktop:**
```sh
curl -s http://127.0.0.1:8093/v1/health
```
The answer has `"status": "ok"`, `"flint"` (one of `ready`, `asleep`, `loading`, `busy`, `unreachable`, `not_configured`, `unknown`) and `"up_since"`.

## Start, stop, restart
These ask for your password (you are in the `wheel` group).
```sh
sudo systemctl restart jarvis-hub.service
```
```sh
sudo systemctl stop jarvis-hub.service
```
```sh
sudo systemctl start jarvis-hub.service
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
systemctl is-active jarvis-hub.service
```

## Health and logs
```sh
systemctl status jarvis-hub.service --no-pager
```
```sh
curl -s http://127.0.0.1:8093/v1/health
```
Through the tailnet, the way the app reaches it:
```sh
curl -s https://nixos.taile9f484.ts.net:8443/v1/health
```
```sh
journalctl -u jarvis-hub.service -n 50 --no-pager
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
nixctl logs jarvis-hub.service
```

## Turn it on or off for good
The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md).

The line is in `hosts/nixos/default.nix`: `my.services.jarvis-hub.enable = true;`.

`nixctl enable` and `nixctl disable` do not work for this module. nixctl builds the option name from the file path, and for a module in its own folder (`modules/services/jarvis-hub/jarvis-hub.nix`) that gives `my.services.jarvis-hub.jarvis-hub`, which does not exist. For the same reason `nixctl map` lists `services/jarvis-hub/jarvis-hub` as `off` even while it runs. Edit the line by hand:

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
git commit -am "jarvis-hub: off" && git push
```
4. Task: wait about a minute. Why: Comin pulls `main` every 60 seconds and switches. Check:
```sh
systemctl is-active jarvis-hub.service
```
To undo, `git revert` the commit on `staging` and push.

Warning from the module: any change to this module's database lines (`ensureDatabases`, `ensureUsers`) restarts Postgres, and Immich with it, for a few seconds.

## Change its settings
Set these in `hosts/nixos/default.nix` (same GitOps steps as above):

| Option | Now | What it does |
|---|---|---|
| `my.services.jarvis-hub.flintUrl` | empty | Flint's llama-server on Minty over Tailscale, e.g. `"http://100.x.y.z:8080"` (example from the module). Empty: Flint is `not_configured` |
| `my.services.jarvis-hub.flintKeyFile` | null | A file holding Flint's API key (an agenix secret) |
| `my.services.jarvis-hub.autoPhoneModel` | `"fast"` | Phone model used when Auto picks the phone: `"fast"` or `"smart"` |
| `my.services.jarvis-hub.passkey.rpId` | `"nixos.taile9f484.ts.net"` | Do not change: every passkey made under the old name breaks |
| `my.services.jarvis-hub.passkey.appId` | `"dev.riley.cassini"` | Do not change: a new id is a new app and breaks its passkeys |
| `my.services.jarvis-hub.passkey.appCertSha256` | Cassini key fingerprint | Empty list turns passkeys, the public file and Funnel off; only the PIN works |

The hub port 8093 and the file port 8097 are fixed in the module (8097 is read-only; 8094 belongs to [nixctl-bridge](nixctl-bridge.md)).

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| App can't connect at all | Tailscale off on the phone, hub down, or Serve route missing | `systemctl is-active jarvis-hub.service` and `tailscale serve status` (look for `:8443`) | Turn Tailscale on; `sudo systemctl restart jarvis-hub.service`; `sudo systemctl restart tailscale-serve.service` |
| App says the PIN is locked | 10 wrong PINs in a row | `journalctl -u jarvis-hub.service -n 50 --no-pager` | Wait 15 minutes. Or clear the lock now: `sudo -u postgres psql -d jarvis -c "UPDATE auth_pin SET failed = 0, locked_until = NULL WHERE id = 1;"` |
| Forgot the PIN | No reset command exists | none | From the code: with no row in `auth_pin`, the next app that connects may set a new PIN. `sudo -u postgres psql -d jarvis -c "DELETE FROM auth_pin;"`, then open the app at once and set it (anyone on your tailnet who connects first could set it) |
| `passkey_off` | `appCertSha256` empty | `grep -n appCertSha256 /etc/nixos/hosts/nixos/default.nix` | Put the fingerprint line back |
| Passkey won't create or `passkey_failed` | App not signed with the Cassini key, or Google can't fetch the file | `curl -s https://nixos.taile9f484.ts.net/.well-known/assetlinks.json` and `journalctl -u tailscale-funnel.service -b --no-pager` | Install a release build signed by the Cassini runner; allow Funnel in the tailnet policy, then `sudo systemctl restart tailscale-funnel.service` |
| `tailscale-funnel` failed: "does not serve Cassini's passkey file" | `cassini-assetlinks` down or something else on 8097 | `curl -s http://127.0.0.1:8097/.well-known/assetlinks.json` | `sudo systemctl restart cassini-assetlinks.service`, then restart `tailscale-funnel.service` |
| "The router didn't answer, so Auto can't pick" | Router down or no model trained yet | `curl -s http://127.0.0.1:8091/health` | See [message router](message-router.md). Meanwhile set the chat to Fast, Smart or Flint |
| Flint `not_configured` | `flintUrl` empty | `curl -s http://127.0.0.1:8093/v1/health` | Set `flintUrl` |
| Flint `unreachable`, "didn't answer within 30 s" | Minty off, asleep, or off the tailnet | `tailscale status` | Wake Minty / start its llama-server |
| Hub keeps restarting | Postgres down or a crash | `journalctl -u jarvis-hub.service -n 100 --no-pager` and `systemctl is-active postgresql.service` | Fix Postgres first (`sudo systemctl restart postgresql.service`; this also restarts Immich briefly) |

## Remove it
1. Turn it off (section above). The hub, `cassini-assetlinks` and Funnel stop; `tailscale-funnel` turns Funnel off; the 8443 Serve route is switched off by `tailscale-serve`.
2. What stays: the `jarvis` database in Postgres (chats, PIN, passkeys). Turning the module off does not drop it.
3. To delete the data for good (cannot be undone):
```sh
sudo -u postgres psql -c "DROP DATABASE jarvis;"
```
4. To get it back: set the line to `true` again. With the database kept, your chats, PIN and passkeys come back as they were. The code itself stays in `modules/services/jarvis-hub/`; deleting that folder removes the service from the repo.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
