# Portainer and Podman

**Device:** NixOS desktop (`nixos`) · **Modules:** `modules/services/podman.nix`, `modules/infra/portainer.nix` · **Last checked:** 2026-12-06

Podman is the container engine on the desktop (Riley's call, Dec 2: "Podman only", no Docker). Portainer CE is a web dashboard to see and manage those containers. Today three things run in Podman: Portainer itself, the [Nod](nod.md) stack, and [Crawl4AI](crawl4ai.md) (since Dec 8, 2026).

## At a glance
| | |
|---|---|
| Address | Portainer: https://nixos.taile9f484.ts.net:9443 (tailnet only). Podman: none (background engine) |
| Local port | Portainer: 127.0.0.1:9000 (HTTP). Podman API: socket `/run/podman/podman.sock`, also at `/run/docker.sock` |
| Unit | `podman.socket` and `podman.service` (engine API), `podman-portainer.service` (the Portainer container), `portainer-setup-code.service`, `portainer-setup-retry.timer` |
| Config | `modules/services/podman.nix`, `modules/infra/portainer.nix` |
| Data | Portainer: `/var/lib/portainer` (mode 0700, root). Podman: its own image and volume storage (location not set in this repo) |
| Secrets | none of their own. The setup step reads `apps_token` from `/run/agenix/ntfy-passwords` |

## How it's set up
Sources: `modules/services/podman.nix`, `modules/infra/portainer.nix`, `modules/network/tailscale.nix`, `modules/core/users.nix`, `README.md` (System configuration).

**Podman**
- `virtualisation.podman.enable` with `dockerSocket.enable`: Podman serves a Docker-compatible API on `/run/docker.sock`, so tools that expect Docker (Nod's compose stack, OpenHands' sandbox) work. Only members of the `podman` group can use it. `rileyt` is in that group (`modules/core/users.nix`). That group is effectively root on this PC.
- `virtualisation.oci-containers.backend = "podman"`: containers declared in Nix run as systemd units named `podman-<name>.service`.
- Safety rule: Podman's port rules skip the NixOS firewall, so a container port with no address would be open on the home network. The module refuses to build if any declared container publishes a port that doesn't start with `127.0.0.1:`. Tailscale Serve publishes what the tailnet needs.

**Portainer**
- Image `docker.io/portainer/portainer-ce:2.45.4`, pinned by digest so a deploy never pulls something new by surprise. (The 3.x releases are Business Edition only.)
- Publishes only its HTTP port, `127.0.0.1:9000`. Its own self-signed HTTPS (9443 inside) and the Edge agent port 8000 are not published. Tailscale Serve gives HTTPS on tailnet port 9443 and forwards to `127.0.0.1:9000`. `--trusted-origins` is set to the tailnet URL.
- Mounts the Podman socket (`/run/podman/podman.sock` as `/var/run/docker.sock`) and `/var/lib/portainer` as `/data`. Runs `--privileged`, as Portainer's Podman install page says. Because the socket is root, Portainer listens on loopback only and the tailnet is the only way in.
- The container is new at every start (its log only has the current start).
- **First admin:** while no admin exists, Portainer prints a one-time setup code in its log at each start, and the setup page asks for it. After 5 minutes with no admin, setup locks until a restart. So:
  - `portainer-setup-code.service` runs after every start. If no admin exists, it reads the code from the log and sends it to the ntfy topic `deploy` (title "Portainer setup code (5 minutes)", tap opens the Portainer address).
  - `portainer-setup-retry.timer` runs every 10 minutes (first 10 minutes after boot). If setup locked with no admin, it restarts Portainer for a fresh code, at most 6 times per boot.
  - Once the admin exists, both do nothing. The code also sits in the journal (and Loki) but stops working the moment the admin is made.
  - It reads `http://127.0.0.1:9000/api/users/admin/check`: `204` admin exists, `404` no admin and setup open, `303` no admin and setup locked.
- Needs `services/podman` and `services/ntfy` on.

## Hook it up
1. **Phone ready for the code.** Subscribe to the ntfy topic `deploy` on the phone (see [ntfy](ntfy.md)), and be on the tailnet.
2. **Make the admin (once).**
   Why: the first person through setup becomes admin.
   When the "Portainer setup code" notification arrives, open https://nixos.taile9f484.ts.net:9443 within 5 minutes, make a username and a password of at least 12 characters, and paste the code.
   Check:
   ```sh
   curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:9000/api/users/admin/check
   ```
   `204` means the admin exists.
3. **Missed the 5 minutes?** Wait: the retry timer restarts Portainer within 10 minutes and a new code arrives. Or restart it yourself (see below).
4. **Point other tools at Podman.** Anything that speaks the Docker API uses `DOCKER_HOST=unix:///run/docker.sock`.

## Use it
**In Portainer** (menu names are Portainer's own): open the local environment, then Containers to see each container, its state, logs (the Logs button), and a console. Images and Volumes list what Podman stores. Don't remove `nod_*` volumes unless you mean to wipe Nod.

**In a terminal** (as yourself, through the root Podman socket):
```sh
podman --remote --url unix:///run/podman/podman.sock ps
```
```sh
podman --remote --url unix:///run/podman/podman.sock ps --all
```
```sh
podman --remote --url unix:///run/podman/podman.sock volume ls
```
```sh
podman --remote --url unix:///run/podman/podman.sock images
```
Plain `podman ps` without `--remote` shows only your own user's (rootless) containers, which is normally an empty list. `sudo podman ps` also shows the system containers (asks for your password).

Containers declared in Nix (Portainer) are managed by systemd: start and stop them with `systemctl`, not in Portainer, or the next deploy or restart undoes the change.

## Start, stop, restart
Each asks for your password.
```sh
sudo systemctl restart podman-portainer.service
```
```sh
sudo systemctl stop podman-portainer.service
```
```sh
sudo systemctl start podman-portainer.service
```
```sh
sudo systemctl restart podman.socket
```
Restarting `podman.socket` cuts Nod and Portainer off from the engine for a moment; restart `nod-server.service` and `podman-portainer.service` after it if they misbehave. Check:
```sh
systemctl is-active podman.socket podman-portainer.service
```

## Health and logs
```sh
systemctl status podman-portainer.service --no-pager
```
```sh
journalctl -u podman-portainer.service -b -n 50 --no-pager
```
```sh
nixctl logs podman-portainer
```
```sh
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:9000/api/users/admin/check
```
```sh
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:9000/
```
```sh
journalctl -u portainer-setup-code.service -b -n 20 --no-pager
```
```sh
systemctl list-timers portainer-setup-retry.timer --no-pager
```
```sh
systemctl status podman.socket --no-pager
```
```sh
journalctl -u podman.service -b -n 30 --no-pager
```
```sh
podman --version
```
```sh
ls -l /run/docker.sock /run/podman/podman.sock
```
```sh
ss -ltn 'sport = :9000'
```
- Once an admin exists, `portainer-setup-code` exits quietly with no message. A line "sent to ntfy topic deploy" means a code went out; "Portainer answered ..., no code sent" means it could not read the setup state.
- `podman.service` is started on demand by the socket; it being inactive between calls is normal.

## Turn it on or off for good
The full deploy flow (staging, check, promote, Comin) is in [GitOps and deploys](gitops-and-deploys.md); `nixctl` is in [nixctl](nixctl.md).

Lines in `hosts/nixos/default.nix`:
```
my.infra.portainer.enable = true; # Portainer: container dashboard, HTTPS on :9443 through Tailscale Serve
my.services.podman.enable = true; # Podman: container engine, with a Docker-compatible socket
```
Portainer and Nod both require Podman: turn them off before Podman, or the build fails.
1. ```sh
   cd /etc/nixos && git switch staging && git pull
   ```
2. Set the line(s) to `false`, or `nixctl disable infra/portainer` (and `nixctl disable services/podman` after Nod and Portainer are off).
3. ```sh
   git commit -am "portainer: turn off" && git push
   ```
   Check: GitHub, Actions, `check` goes green.
4. Within about 60 s Comin switches. Check: `systemctl is-active podman-portainer.service`.

## Change its settings
Portainer options (in `hosts/nixos/default.nix`):
```
my.infra.portainer.port = 9000;          # Portainer's HTTP port on 127.0.0.1
my.infra.portainer.tailnetPort = 9443;   # HTTPS port on the tailnet; also change modules/network/tailscale.nix
my.infra.portainer.ntfyTopic = "deploy"; # where the setup code goes
```
- Updating Portainer: change `image` (tag and digest) in `modules/infra/portainer.nix`. Read the new digest from Docker Hub; never use a bare tag.
- Adding a container the Nix way: a `virtualisation.oci-containers.containers.<name>` block in a module, with every port written as `127.0.0.1:HOST:CONTAINER`, and a Tailscale route in `modules/network/tailscale.nix` if the tailnet needs it.
- Flow: edit on `staging`, commit, push, wait for the check and Comin, then the `curl` lines above.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Never got a setup code | ntfy down, phone not subscribed to `deploy`, or an admin already exists | `journalctl -u portainer-setup-code.service -b -n 20 --no-pager` | Fix ntfy or subscribe; if it says 204, an admin exists already |
| Setup page says it timed out | 5 minutes passed | `curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:9000/api/users/admin/check` (shows 303) | Wait for the retry timer or `sudo systemctl restart podman-portainer.service` |
| Retry gave up | 6 restarts this boot | `journalctl -u portainer-setup-retry.service -b -n 20 --no-pager` | `sudo systemctl restart podman-portainer.service` by hand |
| Portainer shows no containers | It can't reach the socket | `systemctl status podman.socket --no-pager` | `sudo systemctl restart podman.socket`, then restart Portainer |
| Build fails with "publish container ports on 127.0.0.1 only" | A container port has no address | read the message, it names the container | Write the port as `127.0.0.1:HOST:CONTAINER` |
| `podman ps` is empty though containers run | You asked rootless Podman | none | Use the `--remote --url unix:///run/podman/podman.sock` form or `sudo podman ps` |
| Forgot the Portainer password | Not covered by the config | none | Portainer's own reset method; not confirmed from the config. Wiping `/var/lib/portainer` starts setup over (loses Portainer's own settings only, not containers) |

## Remove it
1. Portainer: set `my.infra.portainer.enable = false` and deploy. The container, its helper units and the Tailscale route go. What stays: `/var/lib/portainer` (Portainer's settings and admin user) and the image in Podman. Set it back to `true` to get the same admin back.
2. Podman: only after Nod and Portainer are off. Set `my.services.podman.enable = false` and deploy. What stays: Podman's stored images and volumes (including Nod's `nod_*` data). Turning it back on finds them again.
3. To wipe for good (root, cannot be undone): delete `/var/lib/portainer`; remove Podman volumes and images with `sudo podman volume rm NAME` and `sudo podman image rm NAME`.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
