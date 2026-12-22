# Podman

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/podman.nix` · **Last checked:** 2026-12-21

Podman is the container engine on the desktop (Riley's call, Dec 2: "Podman only", no Docker). Today one thing runs in it: [Crawl4AI](crawl4ai.md) (since Dec 8, 2026). Portainer, the web dashboard that used to sit on top of it, was removed in the Dec 2026 cleanup; the terminal commands below do the same job.

## At a glance
| | |
|---|---|
| Address | none (background engine) |
| Local port | none. API: socket `/run/podman/podman.sock`, also at `/run/docker.sock` |
| Unit | `podman.socket` and `podman.service` (engine API), one `podman-NAME.service` per container (today `podman-crawl4ai.service`) |
| Config | `modules/services/podman.nix` |
| Data | its own image and volume storage (location not set in this repo) |
| Secrets | none |

## How it's set up
Sources: `modules/services/podman.nix`, `modules/core/users.nix`, `modules/services/crawl4ai.nix`.

- `virtualisation.podman.enable` with `dockerSocket.enable`: Podman serves a Docker-compatible API on `/run/docker.sock`, so tools that expect Docker (docker-compose) work. Only members of the `podman` group can use it. `rileyt` is in that group (`modules/core/users.nix`). That group is effectively root on this PC.
- `virtualisation.oci-containers.backend = "podman"`: containers declared in Nix run as systemd units named `podman-<name>.service`.
- Safety rule: Podman's port rules skip the NixOS firewall, so a container port with no address would be open on the home network. The module refuses to build if any declared container publishes a port that doesn't start with `127.0.0.1:`. Tailscale Serve publishes what the tailnet needs.

## Use it
As yourself, through the root Podman socket (no password, because you're in the `podman` group):
```sh
podman --remote --url unix:///run/podman/podman.sock ps
```
```sh
podman --remote --url unix:///run/podman/podman.sock ps --all
```
```sh
podman --remote --url unix:///run/podman/podman.sock logs --tail 50 crawl4ai
```
```sh
podman --remote --url unix:///run/podman/podman.sock volume ls
```
```sh
podman --remote --url unix:///run/podman/podman.sock images
```
Plain `podman ps` without `--remote` shows only your own user's (rootless) containers, which is normally an empty list.

Anything that speaks the Docker API uses `DOCKER_HOST=unix:///run/docker.sock`.

Containers declared in Nix are managed by systemd: start and stop them with `systemctl`, not with `podman stop`, or the next deploy or restart undoes the change. Volumes and images named `nod*`, `openhands-*` or `portainer` are leftovers of removed services: removing a service never deletes its data.

## Start, stop, restart
Each asks for your password.
```sh
pkexec systemctl restart podman.socket
```
```sh
pkexec systemctl restart podman-crawl4ai.service
```
Check:
```sh
systemctl is-active podman.socket podman-crawl4ai.service
```

## Health and logs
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
- `podman.service` is started on demand by the socket; it being inactive between calls is normal.

## Turn it on or off for good
The full deploy flow (staging, check, promote, Comin) is in [GitOps and deploys](gitops-and-deploys.md); `nixctl` is in [nixctl](nixctl.md).

Line in `hosts/nixos/default.nix`:
```
my.services.podman.enable = true; # Podman: container engine, with a Docker-compatible socket
```
Crawl4AI requires Podman: turn it off first, or the build fails.

## Change its settings
- Adding a container the Nix way: a `virtualisation.oci-containers.containers.<name>` block in a module, with every port written as `127.0.0.1:HOST:CONTAINER`, and a Tailscale route in `modules/network/tailscale.nix` if the tailnet needs it. Pin the image by digest, never a bare tag.
- Flow: edit on `staging`, commit, push, wait for the check and Comin, then the health lines above.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Build fails with "publish container ports on 127.0.0.1 only" | A container port has no address | read the message, it names the container | Write the port as `127.0.0.1:HOST:CONTAINER` |
| `podman ps` is empty though containers run | You asked rootless Podman | none | Use the `--remote --url unix:///run/podman/podman.sock` form |
| A container's unit keeps restarting | The image or its settings | `journalctl -u podman-NAME.service -b -n 50 --no-pager` | Read the first error; see that service's guide |

## Remove it
1. Turn off every container module first (today Crawl4AI), then set `my.services.podman.enable = false` and deploy. What stays: Podman's stored images and volumes. Turning it back on finds them again.
2. To wipe for good (root, cannot be undone): `pkexec podman volume rm NAME` and `pkexec podman image rm NAME`.

## Tested
The `--remote` listing commands were run on the desktop on Dec 21, 2026 while writing this. The restart commands come from the config and were not run.
