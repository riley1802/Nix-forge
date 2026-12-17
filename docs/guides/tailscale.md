# Tailscale

**Devices:** NixOS desktop (`nixos`), Minty, Raspberry Pi, Phone (Z Fold 7) · **Module:** `modules/network/tailscale.nix` (desktop) · **Last checked:** 2026-12-06

Tailscale is the private network (the "tailnet", `taile9f484.ts.net`) that joins Riley's devices wherever they are. On the desktop it also publishes each web service as an HTTPS address on the tailnet (Tailscale Serve), and one file on the public internet (Tailscale Funnel) for Cassini's passkeys.

## At a glance
| | |
|---|---|
| Address | `nixos.taile9f484.ts.net` (tailnet IP 100.84.132.3); service pages at `https://nixos.taile9f484.ts.net:PORT` (tailnet only) |
| Local port | Serve forwards to `127.0.0.1:PORT` per service (table below) |
| Unit | `tailscaled.service`, `tailscale-serve.service`, `tailscale-funnel.service` |
| Config | `modules/network/tailscale.nix`; `my.tailnetHost` in `hosts/nixos/default.nix` |
| Data | tailscaled's state file (holds the node key and the last Serve config; path not set by this repo) |
| Secrets | none in the repo (manual login, no auth key) |

## Desktop

### How it's set up

Sources: `modules/network/tailscale.nix`, `modules/network/dnsproxy.nix`, `modules/services/jarvis-hub/jarvis-hub.nix`, `hosts/nixos/default.nix`, README "System configuration".

- `services.tailscale.enable = true`, with manual login and no automatically provisioned auth key (README).
- `extraSetFlags = [ "--accept-dns=false" ]`: Tailscale never replaces the desktop's resolver, [dnsproxy](dnsproxy.md). MagicDNS still answers at `100.100.100.100`, and dnsproxy asks it for names under `taile9f484.ts.net`.
- `tailscale-serve.service` (oneshot, runs once at boot and stays "active"): waits up to 120 s for the node to be `Running`, then runs `tailscale serve --bg --yes --https=PORT http://127.0.0.1:TARGET` for each active route, runs `serve off` for retired ports, and fails if any active port is missing from `tailscale serve status`. It retries every 10 s on failure (up to 6 starts in 15 minutes).
- `tailscale-funnel.service` (oneshot, after `tailscale-serve`): publishes port 443 to the internet, but only after checking that `127.0.0.1:8097/.well-known/assetlinks.json` really is Cassini's passkey file for app `dev.riley.cassini`. If the check fails it turns Funnel off and fails. When passkeys are off it makes sure Funnel is off.
- Funnel is on now, because the Cassini hub is on and `my.services.jarvis-hub.passkey.rpId` and `appCertSha256` are set in `hosts/nixos/default.nix`. Funnel also needs the `funnel` attribute for this machine in the tailnet policy (Tailscale admin console).

Every Serve route (one list in `tailscale.nix`, so serve, serve-off and the status check cannot drift):

| Tailnet address | Goes to | Service | On now |
|---|---|---|---|
| https://nixos.taile9f484.ts.net:2283 | 127.0.0.1:2283 | [Immich](immich.md) | yes |
| https://nixos.taile9f484.ts.net:5678 | 127.0.0.1:5678 | [n8n](n8n.md) | yes |
| https://nixos.taile9f484.ts.net:2586 | 127.0.0.1:2586 | [ntfy](ntfy.md) | yes |
| https://nixos.taile9f484.ts.net:3001 | 127.0.0.1:3001 | [Uptime Kuma](uptime-kuma.md) | yes |
| https://nixos.taile9f484.ts.net:8083 | 127.0.0.1:8083 | Spark | no (Spark off) |
| https://nixos.taile9f484.ts.net:11011 | 127.0.0.1:11011 | Cleanuparr | yes |
| https://nixos.taile9f484.ts.net:3000 | 127.0.0.1:3000 | [Grafana](grafana.md) | yes |
| https://nixos.taile9f484.ts.net:8222 | 127.0.0.1:8222 | [Vaultwarden](vaultwarden.md) | yes |
| https://nixos.taile9f484.ts.net:8095 | 127.0.0.1:8095 | [FreshRSS](freshrss.md) | yes |
| https://nixos.taile9f484.ts.net:9443 | 127.0.0.1:9000 | [Portainer](portainer-and-podman.md) | yes |
| https://nixos.taile9f484.ts.net:8443 | 127.0.0.1:8093 | [Cassini hub](jarvis-hub.md) | yes |
| https://nixos.taile9f484.ts.net:4310 | 127.0.0.1:4310 | [Nod](nod.md) | yes |
| https://nixos.taile9f484.ts.net:3010 | 127.0.0.1:3010 | [Homepage](homepage.md) | yes |
| https://nixos.taile9f484.ts.net:9090 | 127.0.0.1:9090 | [Prometheus](prometheus.md) (no sign-in) | yes, since Dec 7 |
| https://nixos.taile9f484.ts.net:3100 | 127.0.0.1:3100 | [Loki](loki.md) API (no sign-in) | yes, since Dec 7 |
| https://nixos.taile9f484.ts.net:9100 | 127.0.0.1:9100 | Node exporter, `/metrics` ([Prometheus](prometheus.md)) | yes, since Dec 7 |
| https://nixos.taile9f484.ts.net:19531 | 127.0.0.1:19531 | [Journal gateway](journal-gateway-desktop.md), `/browse` (no sign-in) | yes, since Dec 7 |
| https://nixos.taile9f484.ts.net:8888 | 127.0.0.1:8888 | [SearXNG](searxng.md) (no sign-in) | yes, since Dec 8 |
| https://nixos.taile9f484.ts.net:8086 | 127.0.0.1:8086 | [Cassini knowledge](cassini-knowledge.md) Harrier embeddings (no sign-in) | yes, since Dec 17 |
| https://nixos.taile9f484.ts.net:8110 | 127.0.0.1:8110 | [Cassini knowledge](cassini-knowledge.md) Qwen3 reranker (no sign-in) | yes, since Dec 17 |
| https://nixos.taile9f484.ts.net:11235 | 127.0.0.1:11235 | [Crawl4AI](crawl4ai.md) (token on every call but `/health`) | yes, since Dec 8 |
| https://nixos.taile9f484.ts.net:8112 | 127.0.0.1:8112 | [MiniCPM-OCR](minicpm-ocr.md) recognition (llama-server) | no (`my.services.minicpm-ocr.enable` false) |
| https://nixos.taile9f484.ts.net:8113 | 127.0.0.1:8113 | [MiniCPM-OCR](minicpm-ocr.md) parse API | no (`my.services.minicpm-ocr.enable` false) |

A route is "on" when its module's `enable` line is `true`; when a module is turned off, its port moves to the retired list and `serve off` removes it.

Retired ports that are switched off at every boot: 19999 (Netdata), 7575 (homarr), 8081, 8082 (llama.cpp), 8084, 8085 (breeze-tts), 8087 (kokoro), 8088 (open-webui).

The one public address (Funnel):

| Public address | Goes to | What |
|---|---|---|
| https://nixos.taile9f484.ts.net/.well-known/assetlinks.json | 127.0.0.1:8097 (`cassini-assetlinks.service`) | Cassini's passkey file, nothing else |

Not through Serve: Jellyfin is plain HTTP on `http://nixos.taile9f484.ts.net:8096`, and the *arr pages, SSH (22) and RustDesk (21118) are reached on the tailnet IP directly through firewall rules on `tailscale0` (see [Firewall](firewall.md)).

### Hook it up

1. Sign the desktop in to the tailnet (only needed once, or after the node key expires).
   Why: there is no auth key, so login is manual.
   ```sh
   sudo tailscale up
   ```
   It asks for your password, then prints a login link; open it and sign in with the tailnet account.
   Check:
   ```sh
   tailscale status
   ```
   The first line shows `100.84.132.3` and `nixos`.

2. Open a service from another tailnet device.
   Why: confirms Serve and the HTTPS certificate work.
   Open `https://nixos.taile9f484.ts.net:3001` in the phone's browser (Tailscale app connected).
   Check: the Uptime Kuma page loads with a valid padlock.

3. Allow Funnel in the tailnet policy (only if `tailscale-funnel` fails with "Funnel isn't allowed for this machine yet").
   In the Tailscale admin console (login.tailscale.com, Access controls), add the `funnel` node attribute for this machine. The exact policy text is not in this repo.
   Check: `sudo systemctl restart tailscale-funnel`, then `systemctl is-active tailscale-funnel` prints `active`.

### Use it

1. See every device on the tailnet.
   ```sh
   tailscale status
   ```
   Check: each device with its `100.x` address; `offline` marks one that is down.
2. See this desktop's tailnet address.
   ```sh
   tailscale ip -4
   ```
   Check: `100.84.132.3`.
3. See the published routes.
   ```sh
   tailscale serve status
   ```
   Check: one `https://nixos.taile9f484.ts.net:PORT` block per "yes" row in the table.
4. See what is public.
   ```sh
   tailscale funnel status
   ```
   Check: only port 443 is marked as Funnel (public).
5. Check the public file locally.
   ```sh
   curl -fsS http://127.0.0.1:8097/.well-known/assetlinks.json
   ```
   Check: JSON that names `dev.riley.cassini`.

### Start, stop, restart

These ask for your password.
```sh
sudo systemctl restart tailscaled
```
```sh
sudo systemctl restart tailscale-serve
```
```sh
sudo systemctl restart tailscale-funnel
```
Restarting `tailscale-serve` re-applies every route; restarting `tailscale-funnel` re-checks the passkey file and re-publishes port 443. Stopping `tailscaled` takes every service page and SSH off the tailnet:
```sh
sudo systemctl stop tailscaled
```
```sh
sudo systemctl start tailscaled
```
Check:
```sh
systemctl is-active tailscaled tailscale-serve tailscale-funnel
```
Three lines of `active`.

### Health and logs

```sh
tailscale status
```
```sh
systemctl is-active tailscaled tailscale-serve tailscale-funnel
```
```sh
systemctl status tailscale-serve
```
```sh
systemctl status tailscale-funnel
```
```sh
tailscale serve status
```
```sh
tailscale funnel status
```
```sh
journalctl -u tailscaled -b --no-pager -n 50
```
```sh
journalctl -u tailscale-serve -b --no-pager -n 50
```
```sh
journalctl -u tailscale-funnel -b --no-pager -n 50
```
```sh
nixctl logs tailscale-serve
```
Grafana: Explore, Loki, `{unit="tailscale-serve.service"}`.

### Turn it on or off for good

The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md); the `nixctl` commands are in [nixctl](nixctl.md).

The line is `my.network.tailscale.enable = true;` in `hosts/nixos/default.nix`. RustDesk refuses to build without it, and every tailnet page and SSH depend on it.

1. Go to the repo on `staging`.
   ```sh
   cd /etc/nixos
   git switch staging
   git pull
   ```
2. Flip the line.
   ```sh
   nixctl disable network/tailscale
   ```
   (Back on: `nixctl enable network/tailscale`.) With RustDesk on, `nixctl check` fails with "apps/rustdesk needs network/tailscale" until you also run `nixctl disable apps/rustdesk`.
3. Check the config.
   ```sh
   nixctl check
   ```
4. Commit and push.
   ```sh
   git commit -am "tailscale: turn off"
   git push
   ```
   Why: `check.yml` builds on runner `nixos`, `promote` moves `main`, Comin switches within about 60 seconds.
   Check: `systemctl is-active tailscaled`.

### Change its settings

All in `modules/network/tailscale.nix`, then the `staging` commit and push flow.

- Publish a new service: add an entry to `routes`:
  ```nix
  {
    port = 1234;            # tailnet HTTPS port
    target = 5678;          # only if the local port differs
    on = config.my.services.NAME.enable;
  }
  ```
  The service should listen on `127.0.0.1`. Check after deploy: `tailscale serve status` lists `:1234`.
- Stop publishing one: turn its module off; the route goes to the retired list automatically. For a route whose module was deleted, move its port to `retiredPortsExplicit`.
- Funnel: controlled by the Cassini hub's passkey settings in `hosts/nixos/default.nix`. Emptying `appCertSha256` turns Funnel off. Never point Funnel at anything but the passkey file.

### Troubleshooting

**A `https://nixos.taile9f484.ts.net:PORT` page does not load**
- Cause: the service is down, or its Serve route is missing.
- Check:
  ```sh
  tailscale serve status
  ```
  ```sh
  systemctl status tailscale-serve
  ```
- Fix: if the route is missing, `sudo systemctl restart tailscale-serve`. If the route is there, the service behind `127.0.0.1:PORT` is down; check its own guide.

**`tailscale-serve` failed with "tailscaled is not connected yet"**
- Cause: the node was not `Running` within 120 s (network late, or logged out).
- Check: `tailscale status`.
- Fix: if it asks to log in, `sudo tailscale up`; then `sudo systemctl restart tailscale-serve`.

**`tailscale-serve` failed with "missing Tailscale serve route for port N"**
- Cause: a `serve` call did not stick.
- Check: `journalctl -u tailscale-serve -b --no-pager -n 50`.
- Fix: `sudo systemctl restart tailscale-serve`.

**`tailscale-funnel` failed**
- "does not serve Cassini's passkey file; Funnel stays off": `cassini-assetlinks.service` is down or something else is on port 8097. Check `systemctl status cassini-assetlinks` and the `curl` line above.
- "Funnel isn't allowed for this machine yet": add the `funnel` attribute in the tailnet policy (Hook it up, step 3).

**Tailnet names do not resolve on the desktop**
- See [dnsproxy](dnsproxy.md); Tailscale itself does not set DNS here.

### Remove it

Turn it off as above. tailscaled's state stays on disk, so turning it back on reconnects without a new login (unless the node key expired). No service data is lost; the pages simply stop being reachable from other devices.

## Minty

Minty (`rileys-minty`, user `riley`) runs Tailscale 1.104.7 from the Tailscale apt package. Tailnet IP `100.117.150.108`, name `rileys-minty.taile9f484.ts.net`. Unit `tailscaled.service` (system), settings `/etc/default/tailscaled`, state `/var/lib/tailscale/tailscaled.state`.

Serve routes on Minty:

| Address | Goes to | Notes |
|---|---|---|
| `https://rileys-minty.taile9f484.ts.net:8090` | `127.0.0.1:8090` | [PolyStrata](polystrata.md), tailnet only |
| `https://rileys-minty.taile9f484.ts.net` (443) | `127.0.0.1:8096` | **Funnel (public):** the [Qwen connector](qwen-mcp.md) for Claude, behind a GitHub sign-in. Its installer replaced the stale route to `127.0.0.1:7860` (nothing listened there) |

Not through Serve: [qwen serve](qwen-serve.md) listens on Minty's Tailscale address itself at `https://rileys-minty.taile9f484.ts.net:4170`, with a certificate from `tailscale cert`, because qwen serve refuses proxied requests on loopback.

Check it (all ran read-only on Dec 6, 2026):

```sh
tailscale status --self
```

```sh
tailscale serve status
```

```sh
systemctl status tailscaled --no-pager
```

To take the connector off the internet (it keeps running on loopback):

```sh
pkexec tailscale funnel --https=443 off
```

Check: `tailscale funnel status` no longer lists port 443.

## Raspberry Pi

The Pi (`raspberrypi`, user `rileyt`) runs Tailscale 1.104.5 (older than Minty's 1.104.7). Tailnet IP `100.96.188.54`. Unit `tailscaled.service`, active and enabled. It serves nothing through Tailscale Serve. See [Pi-hole](pi-hole.md) for what the Pi does.

Check it from the Pi (ran read-only on Dec 6, 2026):

```sh
tailscale status --self
```

Update it (changes the Pi; not run). Tailscale was installed with apt on the Pi:

```sh
sudo apt update && sudo apt install --only-upgrade tailscale
```

Check: `tailscale version` shows the new number.

## Phone (Z Fold 7)

The Z Fold 7 (`rileys-z-fold7`, tailnet IP `100.88.62.74`) runs the Tailscale Android app. Open the app and make sure the switch at the top says Connected; that's all the phone needs to reach every tailnet address in these guides. On Dec 5 it was connected through a relay rather than directly, which works but is slower. The other tailnet devices are `rileys-surface` (100.87.109.28) and `living-room-tv` (100.80.33.60); both were offline for days on Dec 5.

Check from any computer:

```sh
tailscale status
```

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
