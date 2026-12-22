# Seerr

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/arr/seerr.nix` · **Last checked:** 2026-12-06

Seerr (formerly Jellyseerr) is the request page: pick a show or movie, and it hands the request to Sonarr or Radarr. It does not request music; add artists in [Lidarr](lidarr.md).

## At a glance
| | |
|---|---|
| Address | http://nixos.taile9f484.ts.net:5055 (tailnet only) |
| Local port | 127.0.0.1:5055 |
| Unit | `seerr.service` (expected name from the stock module; confirm with the command under "Health and logs") |
| Config | inside its state directory (not written in the repo; see "Health and logs") |
| Data | same state directory |
| Secrets | none in the repo; the API keys it uses for Jellyfin, Sonarr and Radarr live in its own settings |

## How it's set up

Source files: `modules/services/arr/seerr.nix`, `hosts/nixos/default.nix`, `README.md` ("Media stack"), `docs/agents/lessons.md` ("Media stack and PIA").

- The stock NixOS `services.seerr` module runs it. The module comment says Jellyseerr's module was renamed to Seerr and the old name still works.
- `openFirewall = false`; the repo opens TCP 5055 only on `tailscale0`. The home network and the VPN cannot reach it. There is no Tailscale Serve (HTTPS) route.
- It does not touch media files, so it is not in the `media` group and does not depend on the game drive.
- Which user it runs as and where it keeps its data are the module's defaults and are not written in this repo.

Menu names inside Seerr's pages come from the app, not from this repo.

## Hook it up

All of these are set inside Seerr's settings pages and saved in its data, not in the repo.

- **Jellyfin:** server `127.0.0.1`, port `8096`, URL base left empty. An earlier setup with a wrong URL base broke this (`docs/agents/lessons.md`, Oct 28). See [Jellyfin](jellyfin.md).
- **Sonarr:** `127.0.0.1`, port `8989`, with Sonarr's API key. See [Sonarr](sonarr.md).
- **Radarr:** `127.0.0.1`, port `7878`, with Radarr's API key. See [Radarr](radarr.md).
- **Phone:** open `http://nixos.taile9f484.ts.net:5055` with Tailscale on. In Chrome, see Troubleshooting.
- **What's running** checks Seerr's address every minute and tells your phone (ntfy `uptime`) if it stops answering ([What's running](whats-running.md)).

Check for each: Seerr's settings page shows the connection test as passing.

## Use it

1. **Open it.** On the desktop: `http://127.0.0.1:5055`. Check: the Seerr page loads and you are signed in.
2. **Request something.** Search for the title, open it, press Request. Why: Seerr sends it to Sonarr (shows) or Radarr (movies), which then search through Prowlarr. Check: the title shows as requested, and it appears in Sonarr's or Radarr's list.
3. **Follow it.** The title moves to available once Jellyfin has it. The whole path is in [Media layout](media-layout.md).

## Start, stop, restart

Each asks for your password.

```sh
sudo systemctl restart seerr.service
```

```sh
sudo systemctl stop seerr.service
```

```sh
sudo systemctl start seerr.service
```

Check:

```sh
systemctl is-active seerr.service
```

## Health and logs

Confirm the unit name and see where it keeps its data:

```sh
systemctl list-units --all --no-pager 'seerr*' 'jellyseerr*'
```

```sh
systemctl show -p User -p StateDirectory -p WorkingDirectory -p ExecStart seerr.service --no-pager
```

```sh
systemctl status seerr.service --no-pager
```

```sh
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:5055/
```

A 200 or 300 number means the page answers.

```sh
nixctl logs seerr
```

## Turn it on or off for good

The line is `my.services.arr.seerr.enable = true;` in `hosts/nixos/default.nix`. Nothing else depends on Seerr.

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

2. Flip it (`disable` deletes the line, `enable` adds it). Check: `git diff` shows one line.

```sh
nixctl disable services/arr/seerr
```

3. Commit and push; `check.yml` builds, `promote` moves `main`, Comin switches within about 60 seconds.

```sh
git commit -am "disable seerr"
```

```sh
git push
```

4. Check:

```sh
gh run list --workflow check.yml --limit 3
```

Then `systemctl is-active seerr.service`.

## Change its settings

- Connections, users and request rules: in Seerr's own Settings pages. They survive restarts.
- Port or firewall: `modules/services/arr/seerr.nix`, then commit and push on `staging`.

## Troubleshooting

| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Page does not load in Chrome at the `ts.net` address | Chrome upgrades `http://*.ts.net` to HTTPS (`docs/agents/lessons.md`); 5055 has no certificate | `curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:5055/` on the desktop | Use the desktop's tailnet IP (`tailscale ip -4`) with `:5055`, or open it on the desktop |
| Page down everywhere | Service stopped or crashed | `systemctl status seerr.service --no-pager` | `sudo systemctl restart seerr.service`, then read `nixctl logs seerr` |
| Request stays "requested" | Sonarr or Radarr cannot find or download it | Sonarr/Radarr Activity page | See [Sonarr](sonarr.md), [Radarr](radarr.md), [Prowlarr](prowlarr.md) |
| "Jellyfin" connection fails | Jellyfin down or URL base not empty | `systemctl is-active jellyfin.service` | Start Jellyfin; clear the URL base in Seerr |
| Music cannot be requested | By design | none | Add artists in Lidarr |

## Remove it

1. Turn it off as above.
2. To delete the code: remove `modules/services/arr/seerr.nix` and its line in `hosts/nixos/default.nix`, run `nixctl check`, then commit and push.
3. What stays: Seerr's state directory (shown by the `systemctl show` command above) with its users, requests and settings. No media is touched.
4. To get it back: turn it on again; it reuses that directory.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
