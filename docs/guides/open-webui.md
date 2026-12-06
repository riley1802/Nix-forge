# Open WebUI, Docker and the compose apps

**Device:** Minty (`rileys-minty`, user `riley`) · **Installed by hand** (Docker) · **Last checked:** 2026-12-06

Open WebUI is a ChatGPT-style web page for local models. It runs as a Docker container on Minty. This guide also covers Docker itself and the other compose apps you have on disk.

## At a glance
| | |
|---|---|
| Address | http://127.0.0.1:3000 on Minty, or http://100.117.150.108:3000 from the tailnet |
| Version | Open WebUI 0.11.4 |
| Container | port 0.0.0.0:3000 → container 172.17.0.2:8080 (container name not checked) |
| Compose files | `~/Documents/open-webui-0.11.4` |
| Docker | Docker Engine 29.7.2, `docker.service` (system), socket `/run/docker.sock` |
| Also installed | Docker Desktop in `/opt/docker-desktop` (not running) |

## How it's set up
- Port 3000 listens on **every** address, so anything on your LAN or tailnet can open it. Its own sign-in is the only lock.
- Your account isn't in the `docker` group, so every `docker` command needs `sudo`. The plain `docker` command also defaults to Docker Desktop's context, so point it at the engine: `sudo docker --context default ...` or `DOCKER_HOST=unix:///var/run/docker.sock`.

## Hook it up to PolyStrata
In Open WebUI: **Admin Panel → Settings → Connections → OpenAI API**, add `http://172.17.0.1:8090/v1` with the key from `~/.config/polystrata/api-key`. Why 172.17.0.1: inside the container, `127.0.0.1` is the container itself. Catch: PolyStrata listens only on 127.0.0.1, so this fails unless PolyStrata also listens on the Docker bridge. Not set up or tested.

## Use it
Open http://127.0.0.1:3000 and sign in.

## Start, stop, restart
```sh
sudo docker --context default ps -a
```
Check: find Open WebUI's container name. Then:
```sh
sudo docker --context default restart <name>
```
Or from the compose folder: `cd ~/Documents/open-webui-0.11.4 && sudo docker compose up -d` (start) or `sudo docker compose down` (stop; data in its volume stays).

## Health and logs
```sh
curl -s http://127.0.0.1:3000/health
```
Check: `{"status":true}`.
```sh
curl -s http://127.0.0.1:3000/api/version
```
```sh
sudo docker --context default logs --tail 50 <name>
```
```sh
systemctl status docker --no-pager
```

## Update
Edit the image tag in the compose file, then `sudo docker compose pull && sudo docker compose up -d` in that folder. Back up its volume first.

## Other compose apps (not running)
- **AFFiNE** (notes/whiteboard): `~/affine`, port 3010 when up. Start with `cd ~/affine && sudo docker compose up -d`.
- **Open Notebook** (NotebookLM-style research): `~/Documents/open-notebook-1.14.0`. Start the same way from its folder.
Read each folder's compose file for ports and keys before starting.

## Troubleshooting
| Symptom | Fix |
|---|---|
| `permission denied` on docker.sock | Use `sudo`, or add yourself to the docker group (`sudo usermod -aG docker riley`, then log out and in). That group is root-equivalent. |
| `Cannot connect to the Docker daemon` without sudo | The CLI is on Docker Desktop's context; add `--context default` |
| Page loads but no models | Connection to PolyStrata not set up (see above) |

## Remove it
`cd ~/Documents/open-webui-0.11.4 && sudo docker compose down -v` (the `-v` deletes its data). Remove Docker Desktop with `sudo apt remove docker-desktop` if you don't use it.

## Tested
Ran read-only on Minty on Dec 6, 2026: `curl -sI :3000` (200, uvicorn), `/health`, `/api/version`, `systemctl status docker`. Denied: `docker ps` without sudo. Not run: anything with sudo, compose, the PolyStrata hookup.
