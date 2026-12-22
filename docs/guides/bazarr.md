# Bazarr

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/arr/bazarr.nix` · **Last checked:** 2026-12-06

Bazarr finds and downloads subtitles for the shows in Sonarr and the movies in Radarr, and saves them next to the video files so Jellyfin shows them.

## At a glance
| | |
|---|---|
| Address | http://nixos.taile9f484.ts.net:6767 (tailnet only) |
| Local port | 127.0.0.1:6767 |
| Unit | `bazarr.service` |
| Config | inside its state directory (module default, not written in the repo; see "Health and logs") |
| Data | same; subtitle files land beside the videos in `/vault/media/library/tv` and `/vault/media/library/movies` |
| Secrets | none in the repo; subtitle-site logins and the Sonarr/Radarr API keys live in Bazarr's settings |

## How it's set up

Source files: `modules/services/arr/bazarr.nix`, `modules/services/arr/media.nix`, `README.md` ("Media stack"), `hosts/nixos/default.nix`.

- Stock NixOS `services.bazarr` module, group `media`, `UMask=0002` so subtitle files stay writable for the other media apps.
- `openFirewall = false`; the repo opens 6767 only on `tailscale0`.
- Needs `services/arr/media` (build check). It is tied to the media folders like the other apps, so it stops when the game drive goes away and `media-stack-boot` starts it once the drive appears ([Media layout](media-layout.md)).
- Not on the VPN. Subtitle downloads use the normal home connection.
- `README.md` notes it does nothing until a language profile is chosen.

Menu names inside Bazarr come from the app, not from this repo.

## Hook it up

Set in Bazarr's Settings pages and saved in its data:

- **Sonarr:** address `127.0.0.1`, port `8989`, Sonarr's API key ([Sonarr](sonarr.md)).
- **Radarr:** address `127.0.0.1`, port `7878`, Radarr's API key ([Radarr](radarr.md)).
- **Languages:** create a language profile and set it as the default for series and movies. Why: without it Bazarr searches for nothing.
- **Providers:** the subtitle sites to search.
- Bazarr sees the same `/vault/media/library/...` paths as Sonarr and Radarr, so no path mapping is needed.
- **What's running** checks Bazarr's address every minute and tells your phone (ntfy `uptime`) if it stops answering ([What's running](whats-running.md)).

Check: Bazarr's Series and Movies pages list your library.

## Use it

1. **Open it.** `http://127.0.0.1:6767`. Check: the page loads.
2. **See what is missing.** The Wanted pages list episodes and movies without subtitles in your profile's languages. Check: items appear there.
3. **Search one.** Open a show or movie and run a manual search. Check: a `.srt` (or other subtitle) file appears beside the video:

```sh
ls /vault/media/library/movies
```

4. **Prefer text subtitles.** Image subtitles (PGS) force Jellyfin to re-encode the picture; text ones (SRT) do not.

## Start, stop, restart

Each asks for your password.

```sh
sudo systemctl restart bazarr.service
```

```sh
sudo systemctl stop bazarr.service
```

```sh
sudo systemctl start bazarr.service
```

Check:

```sh
systemctl is-active bazarr.service
```

## Health and logs

```sh
systemctl status bazarr.service --no-pager
```

```sh
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:6767/
```

A 200 or 300 number means the page answers.

```sh
nixctl logs bazarr
```

Where Bazarr keeps its data and as which user it runs:

```sh
systemctl show -p User -p Group -p StateDirectory -p WorkingDirectory -p ExecStart bazarr.service --no-pager
```

## Turn it on or off for good

The line is `my.services.arr.bazarr.enable = true;` in `hosts/nixos/default.nix`.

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
nixctl disable services/arr/bazarr
```

3. Commit and push; Comin switches within about 60 seconds of `main` moving.

```sh
git commit -am "disable bazarr"
```

```sh
git push
```

4. Check:

```sh
gh run list --workflow check.yml --limit 3
```

Then `systemctl is-active bazarr.service`.

## Change its settings

- **Languages, providers, Sonarr/Radarr connections:** in Bazarr's Settings; they survive restarts.
- **Port, firewall, umask:** `modules/services/arr/bazarr.nix`, then commit and push on `staging`.

## Troubleshooting

| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Nothing ever downloads | No language profile chosen | Bazarr's Languages settings | Create a profile and make it the default |
| Page down | Service stopped or drive missing | `systemctl is-active bazarr.service` and `findmnt /vault/media` | [Media layout](media-layout.md), then `sudo systemctl start bazarr.service` |
| Chrome will not open the `ts.net` address | Chrome upgrades `http://*.ts.net` to HTTPS | the `curl` check above | Use the tailnet IP (`tailscale ip -4`) with `:6767` |
| Cannot reach Sonarr or Radarr | That app is down or the API key changed | `systemctl is-active sonarr.service radarr.service` | Start it; paste the new key in Bazarr |
| Subtitle file cannot be written | Group or permissions on the media view | `ls -ld /vault/media/library/movies` shows group `media` | [Media layout](media-layout.md) |

## Remove it

1. Turn it off as above.
2. To delete the code: remove `bazarr.nix`, its line in `hosts/nixos/default.nix`, and `"bazarr"` in the list near the end of `media.nix` and in the `media-stack-boot` loop. Run `nixctl check`, then commit and push.
3. What stays: Bazarr's state directory and every subtitle file already saved beside the videos.
4. To get it back: turn it on again; it reuses its state directory.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
