# Cleanuparr

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/media/cleanuparr.nix` · **Last checked:** 2026-12-06

Cleanuparr watches the download queues of Sonarr, Radarr, Lidarr and qBittorrent and removes downloads that are stalled, failed or blocked, so a replacement can be grabbed. Its cleaners stay off until Riley turns them on.

## At a glance
| | |
|---|---|
| Address | https://nixos.taile9f484.ts.net:11011 (tailnet only, through Tailscale Serve) |
| Local port | 127.0.0.1:11011 |
| Unit | `cleanuparr.service` |
| Config | `/var/lib/cleanuparr` (mode 700, its SQLite files) |
| Data | `/var/lib/cleanuparr` |
| Secrets | none in the repo; its login and the API keys it stores are in `/var/lib/cleanuparr` |

## How it's set up

Source files: `modules/media/cleanuparr.nix`, `modules/network/tailscale.nix`, `modules/media/media.nix`, `README.md` ("Media stack"), `docs/agents/lessons.md` (Nov 12).

- nixpkgs has no Cleanuparr, so the module downloads the official 2.10.12 Linux build from GitHub (pinned by hash) and runs it in a small compatibility wrapper (an "FHS env", which gives it the usual Linux file layout it expects).
- Its own system user `cleanuparr`, also in the `media` group, so it sees `/vault/media/downloads` exactly as qBittorrent does. That is why the download-directory mapping in its client settings stays empty.
- Settings passed in: `PORT=11011`, `BIND_ADDRESS=127.0.0.1`, `CLEANUPARR_CONFIG_PATH=/var/lib/cleanuparr`. It listens on this computer only.
- Tailscale Serve (`modules/network/tailscale.nix`, unit `tailscale-serve.service`) puts HTTPS on port 11011 of the tailnet name and passes it to `127.0.0.1:11011`. This is needed because Chrome forces HTTPS for `*.ts.net` addresses.
- `Restart=on-failure` after 5 s. It is tied to the media folders, so it stops when the game drive goes away and `media-stack-boot` starts it later.
- A desktop launcher named **Cleanuparr** opens `http://127.0.0.1:11011` in a Chrome app window.

Menu names inside Cleanuparr come from the app, not from this repo.

## Hook it up

All set inside Cleanuparr and saved in `/var/lib/cleanuparr`:

- **qBittorrent:** `http://127.0.0.1:8080` (no login needed from this computer). Leave the download-directory mapping empty.
- **Sonarr** `http://127.0.0.1:8989`, **Radarr** `http://127.0.0.1:7878`, **Lidarr** `http://127.0.0.1:8686`, each with its API key.
- Check: each connection's test in Cleanuparr passes.

## Use it

1. **Open it.** Use the Cleanuparr launcher in the app menu, or `https://nixos.taile9f484.ts.net:11011` from another tailnet device. Check: the page loads.
2. **First visit creates the login** (`README.md`). Pick a username and password and keep them in your password manager. Check: you land on the main page after signing in.
3. **Turn Dry run on first** in its General page. Why: with Dry run off, an enabled cleaner really deletes downloads. Check: the General page shows Dry run on.
4. **Enable a cleaner.** The stall rule named `stalled` removes a stalled grab after 3 strikes (`docs/agents/lessons.md`, Nov 12), so Sonarr, Radarr or Lidarr can search for a replacement. With Dry run on, read its log to see what it would have removed before turning Dry run off.

## Start, stop, restart

Each asks for your password.

```sh
sudo systemctl restart cleanuparr.service
```

```sh
sudo systemctl stop cleanuparr.service
```

```sh
sudo systemctl start cleanuparr.service
```

Check:

```sh
systemctl is-active cleanuparr.service
```

## Health and logs

```sh
systemctl status cleanuparr.service --no-pager
```

```sh
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:11011/
```

A 200 or 300 number means it answers.

```sh
nixctl logs cleanuparr
```

Is the Tailscale HTTPS route there?

```sh
tailscale serve status
```

It should list port `11011` proxying to `http://127.0.0.1:11011`.

```sh
systemctl is-active tailscale-serve.service
```

## Turn it on or off for good

The line is `my.media.cleanuparr.enable = true;` in `hosts/nixos/default.nix`. Turning it off also makes `tailscale-serve` remove the 11011 route on the next switch.

1. Go to the repo on staging. Check: `git status` says `On branch staging`.

```sh
cd /etc/nixos
```

```sh
git switch staging
```

```sh
git pull
```

2. Flip it. Check: `git diff` shows one line.

```sh
nixctl disable media/cleanuparr
```

3. Commit and push; Comin switches within about 60 seconds of `main` moving.

```sh
git commit -am "disable cleanuparr"
```

```sh
git push
```

4. Check:

```sh
gh run list --workflow check.yml --limit 3
```

Then `systemctl is-active cleanuparr.service`.

## Change its settings

- **Cleaners, rules, Dry run, connections:** inside Cleanuparr; saved in `/var/lib/cleanuparr`.
- **Version:** change `version` in `cleanuparr.nix`. The `hash` must change too; the build fails and prints the new hash if it is wrong, which is expected. Check the release page linked in the file first.
- **Port:** `PORT` in `cleanuparr.nix` and its 11011 route (in the same file) must match.

Commit and push on `staging` after a `.nix` change.

## Troubleshooting

| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Tailnet address fails, desktop launcher works | Tailscale Serve route missing | `tailscale serve status` | `sudo systemctl restart tailscale-serve.service` |
| Nothing loads at all | Service down, often because the game drive is missing | `systemctl is-active cleanuparr.service` and `findmnt /vault/media` | [Media layout](media-layout.md), then `sudo systemctl start cleanuparr.service` |
| Downloads vanished unexpectedly | A cleaner ran with Dry run off | `nixctl logs cleanuparr` | Turn Dry run on; re-grab in the app |
| Stalled downloads are not removed | Cleaner off or Dry run on | its General and cleaner pages | Enable the cleaner, then turn Dry run off once its log looks right |
| Forgot the login | It is stored only in its own database | none | Not confirmed from the config how to reset it; stopping the service and moving `/var/lib/cleanuparr` aside starts fresh (the connections must be re-entered) |
| Cannot connect to Sonarr/Radarr/Lidarr | That app is down or its API key changed | `systemctl is-active sonarr.service radarr.service lidarr.service` | Start it; paste the new key |

## Remove it

1. Turn it off as above.
2. To delete the code: remove `cleanuparr.nix`, its line in `hosts/nixos/default.nix`, the 11011 entry in `retiredPortsExplicit` in `modules/network/tailscale.nix` (so tailscaled drops the route), and `cleanuparr` in the `media-stack-boot` loop in `media.nix`. Run `nixctl check`, then commit and push.
3. What stays: `/var/lib/cleanuparr` (login, rules, stored API keys) and the `cleanuparr` user's files. No downloads or library files are touched.
4. To get it back: turn it on again; it reuses `/var/lib/cleanuparr`.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
