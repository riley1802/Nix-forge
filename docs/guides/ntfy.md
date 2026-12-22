# ntfy

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/ntfy.nix` · **Last checked:** 2026-12-06

ntfy is the push-notification server for the phone. Radarr, Sonarr, Lidarr, Uptime Kuma, the deploy report, the n8n export and Portainer's setup step post short messages to topics here, and the ntfy app on the phone shows them.

## At a glance
| | |
|---|---|
| Address | https://nixos.taile9f484.ts.net:2586 (tailnet only) |
| Local port | 127.0.0.1:2586 (on this PC: http://127.0.0.1:2586) |
| Unit | `ntfy-sh.service` |
| Config | `modules/services/ntfy.nix` |
| Data | ntfy's message cache, kept by the NixOS ntfy module in its own state folder (path not set in this repo) |
| Secrets | `secrets/ntfy-auth.age` → `/run/agenix/ntfy-auth` (users, tokens, topic access); `secrets/ntfy-passwords.age` → `/run/agenix/ntfy-passwords` (the phone password and the `apps_token`). Both root only |

## How it's set up
Sources: `modules/services/ntfy.nix`, `modules/network/tailscale.nix`, `README.md` (ntfy section), `modules/core/deploy-report.nix`, `modules/infra/portainer.nix`, `modules/services/n8n-export.nix`.

- ntfy 2.26.0 from nixos-26.05. Listens on `127.0.0.1:2586`; Tailscale Serve gives HTTPS on 2586 of the tailnet name (Chrome and the iOS app need HTTPS). `base-url` is `https://nixos.taile9f484.ts.net:2586`, `behind-proxy` is on. The firewall accepts 2586 on `tailscale0` only.
- Access: anonymous users are denied (`auth-default-access = deny-all`), login is on, sign-up is off.
- Users (made at start from `/run/agenix/ntfy-auth`, so the password hashes are not in the Nix store):

| Who | User | Can |
|---|---|---|
| Phone | `rileyt` | read and publish every topic |
| Apps on this PC | `apps` | publish only, with a token (`apps_token`) |

- Topics:

| Topic | Who posts | When |
|---|---|---|
| `movies` | Radarr | a movie is imported |
| `shows` | Sonarr | an episode is imported |
| `music` | Lidarr | a release is imported |
| `uptime` | Uptime Kuma (until it is removed in the Dec 2026 cleanup), and [What's running](whats-running.md) | Kuma: a monitor changes state. What's running: a service crashes or stops answering (priority 4), and when it is back (priority 2, no sound) |
| `deploy` | the deploy report (`modules/core/deploy-report.nix`), and [Portainer](portainer-and-podman.md)'s first-admin setup code | only when a deploy fails; the Portainer code only while no admin exists |
| `backup` | the nightly n8n workflow export | only when a run fails |
| `overnight` | the [overnight agent](overnight-agent.md), which is off | nothing posts here now |

- Messages stay cached 24 hours (`cache-duration`), across a reboot, so a phone that was off overnight still gets them.
- iOS: it cannot keep its own background connection, so each message also sends a wake-up through `ntfy.sh` (`upstream-base-url`). The wake-up says only "New message" plus the message id; the phone then fetches the real title and body from this PC over the tailnet. Android does not use the wake-up; it keeps its own connection, so the phone must be on the tailnet.
- The service restarts automatically on failure (5 s) and whenever `ntfy-auth.age` changes on a deploy.
- What triggers Radarr/Sonarr/Lidarr/Uptime Kuma notifications is set inside each app (their ntfy connections are in their own databases, not in this repo).

## Hook it up
1. **Read the phone password.**
   ```sh
   pkexec cat /run/agenix/ntfy-passwords
   ```
   Why: the phone signs in as `rileyt` with it. It asks for your password and prints the file; don't paste it anywhere else.
   Check: the file prints a phone password and an `apps_token` line.
2. **Phone: Tailscale on.** The server is tailnet only.
3. **Phone: install the ntfy app** and set the default server to `https://nixos.taile9f484.ts.net:2586`, with no trailing slash (the iOS app only wakes for an exact match).
4. **Sign in** as `rileyt` with the password from step 1.
5. **Subscribe** to `movies`, `shows`, `music`, `uptime`, and `deploy` if you want failed-deploy alerts.
   Check: send a test (see Use it) and it arrives.
6. **Android only:** turn off battery optimization for ntfy, or notifications stop after the phone sleeps.
7. **Hook up an app that should post (for example Uptime Kuma).**
   Server `http://127.0.0.1:2586` (the app is on this PC), the topic, and the `apps_token` from step 1 as an access token. See [Uptime Kuma](uptime-kuma.md). In the *arr apps it is Settings, Connect, ntfy.

## Use it
1. **Send a test message as yourself.**
   ```sh
   curl -u rileyt -d "test from the desktop" http://127.0.0.1:2586/deploy
   ```
   Why: proves the server, your login and the phone subscription in one go. `curl` asks for the `rileyt` password.
   Check: the phone shows the message; curl prints a line of JSON with an `id`.
2. **Change what an app notifies about** (grabs, upgrades): in that app, Settings, Connect, the ntfy connection. Grabs and upgrades are off today.
3. **Read old messages:** open the topic in the phone app or in the web app at http://127.0.0.1:2586 (sign in first). Only the last 24 hours are kept.

## Start, stop, restart
Each asks for your password.
```sh
sudo systemctl restart ntfy-sh.service
```
```sh
sudo systemctl stop ntfy-sh.service
```
```sh
sudo systemctl start ntfy-sh.service
```
While it is stopped, apps that post get errors and messages are lost (the cache keeps only what reached it). Check:
```sh
systemctl is-active ntfy-sh.service
```

## Health and logs
```sh
systemctl status ntfy-sh.service --no-pager
```
```sh
journalctl -u ntfy-sh.service -b -n 50 --no-pager
```
```sh
nixctl logs ntfy-sh
```
```sh
curl -s http://127.0.0.1:2586/v1/health
```
```sh
ss -ltn 'sport = :2586'
```
- `/v1/health` is ntfy's own health page (not set in the config); `{"healthy":true}` means it is up.
- Failed-deploy alerts come from `deploy-report@<commit>.service`; if a deploy failed but no message came, read that unit's log.

## Turn it on or off for good
The full deploy flow (staging, check, promote, Comin) is in [GitOps and deploys](gitops-and-deploys.md); `nixctl` is in [nixctl](nixctl.md).

Line in `hosts/nixos/default.nix`:
```
my.services.ntfy.enable = true; # ntfy: simple HTTP-based push notifications
```
Portainer will not build with ntfy off (it sends its setup code through ntfy).
1. ```sh
   cd /etc/nixos && git switch staging && git pull
   ```
2. Set `false` (or `true`), or `nixctl disable services/ntfy` / `nixctl enable services/ntfy`.
3. ```sh
   git commit -am "ntfy: turn off" && git push
   ```
   Check: GitHub, Actions, `check` goes green.
4. Within about 60 s Comin switches. Check: `systemctl is-active ntfy-sh.service`.

## Change its settings
- Server settings: the `settings` block in `modules/services/ntfy.nix` (names from https://docs.ntfy.sh/config/). For example `cache-duration`.
- Users, tokens and who may read or write which topic: inside the encrypted `secrets/ntfy-auth.age`. The phone password and `apps_token` are in `secrets/ntfy-passwords.age`. Edit them from `/etc/nixos` with agenix (it opens the decrypted file in your editor and re-encrypts on save):
  ```sh
  cd /etc/nixos && AGENIX_RULES=secrets/secrets.nix agenix -e ntfy-auth.age
  ```
  The exact format inside `ntfy-auth.age` is not readable from the repo; keep the existing lines' shape. If you change the `apps` token, change `apps_token` in `ntfy-passwords.age` too, or the deploy report, n8n export alerts and Portainer's setup step stop posting.
- A new topic just needs a line in the access list in `ntfy-auth.age`. `tools/ntfy-add-topic.sh <new> [like]` does that for you: it gives the new topic the same access as `like` (default `deploy`) and re-encrypts the file, printing only the access entries. Run it on the desktop from the repo, then commit and push.
- Flow: commit the changed file on `staging`, push, wait for the check and Comin (ntfy restarts by itself when `ntfy-auth.age` changes), then send the test message above.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Nothing arrives on the phone | Phone off the tailnet, or not subscribed | open https://nixos.taile9f484.ts.net:2586 in the phone browser | Turn Tailscale on; subscribe to the topic |
| iOS shows only "New message" | Phone couldn't reach this PC to fetch the body | same | Reconnect to the tailnet; the body loads then |
| Android stops after a while | Battery optimization | phone settings | Exempt ntfy |
| An app gets 401/403 when posting | Wrong token or the topic isn't writable for `apps` | `journalctl -u ntfy-sh.service -b -n 50 --no-pager` | Use the current `apps_token`; add the topic to the access list |
| ntfy fails at boot | Secrets not decrypted yet | `systemctl status ntfy-sh.service --no-pager` | It retries every 5 s; if it stays failed, `sudo systemctl restart ntfy-sh.service` |
| Test curl says unauthorized | Wrong `rileyt` password | `pkexec cat /run/agenix/ntfy-passwords` | Use the password from that file |

## Remove it
1. Turn off Portainer first (it requires ntfy), then set `my.services.ntfy.enable = false` and deploy. The server and its Tailscale route go.
2. What stays: the two `.age` files in `secrets/`. The 24-hour message cache is not worth keeping.
3. To get it back: set it to `true`. Same users and topics (they come from the secret).
4. Apps that post (deploy report, n8n export, *arr, Uptime Kuma) just fail to notify while it is off.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
