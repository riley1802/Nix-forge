# AV1 trial

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/arr/av1-trial/av1-trial.nix` · **Last checked:** 2026-12-06

A one-time test Riley asked for on Dec 3 2026: it encodes one whole movie to AV1 on the CPU, measures time, size, quality and decode speed, and puts the copy next to the original in Jellyfin so both can be played back to back. A second job checks every 5 minutes whether Jellyfin's Intel QuickSync transcoding works. The original movie is only read, never changed.

## At a glance
| | |
|---|---|
| Address | none (background jobs); results show in Jellyfin as "AV1 Trial - (movie)" |
| Local port | none |
| Units | `av1-trial-1.service` (the encode, run id `1`); `av1-trial-qsv.service` + `av1-trial-qsv.timer` (QuickSync check) |
| Config | `modules/services/arr/av1-trial/av1-trial.nix`, `trial.sh`, `hwcheck.sh`, `PLAYBACK-TEST.md` |
| Data | `/var/lib/av1-trial` (report, progress, log); `/var/lib/av1-trial-qsv` (QuickSync check); the copy in `/vault/media/library/movies/AV1 Trial - <movie>/` |
| Secrets | none |

## How it's set up

Source files: `modules/services/arr/av1-trial/av1-trial.nix`, `trial.sh`, `hwcheck.sh` and `PLAYBACK-TEST.md` in the same folder, `.github/workflows/av1-trial-report.yml`, `hosts/nixos/default.nix`.

**The encode (`av1-trial-1.service`)**

- The unit name carries the run id (`runId`, default `"1"`; the host file does not change it), so it is `av1-trial-1.service`. A deploy never restarts a run that is under way; changing the run id starts a new run.
- Runs once at boot or deploy (`Type=exec`, so the deploy does not wait for it), as user `av1-trial` in group `media`, at the lowest CPU and disk priority (`Nice=19`, batch CPU, idle disk) so it stays out of Jellyfin's and the desktop's way.
- Picks the movie: with `movie` empty (the default), the shortest 1080p SDR H.264 movie of at least an hour, then any 1080p SDR movie of an hour, then any movie of an hour. Files under 300 MB are skipped.
- Encodes with SVT-AV1, preset 4, CRF 28, 10-bit, copying every audio track, subtitles and chapters (subtitles only for MKV sources). Writes to a hidden `.encoding.mkv` and renames it only when done, so Jellyfin never sees half a movie.
- Measures: encode time and speed, file and video size before and after, decode speed with `dav1d` on 2 threads over 2 minutes (a stand-in for a weak player), HDR metadata if the source is HDR, and VMAF quality (every 5th frame).
- Writes `/var/lib/av1-trial/report.txt` (copied there after the encode and again at the end), `report-1.txt`, `report.json` (only when fully finished), `progress.txt` (live encode progress), `service.log`. When done it creates `done-1`; later starts just print "already ran" and exit.
- Output: `/vault/media/library/movies/AV1 Trial - <movie>/AV1 Trial - <movie> - AV1.mkv`.

**The QuickSync check (`av1-trial-qsv`)**

- Runs as the `jellyfin` user with Jellyfin's own environment and ffmpeg, so it sees what Jellyfin sees. The timer starts it 1 minute after it is set up and then every 5 minutes.
- Once per run id: checks the iGPU at PCI `0000:00:02.0` and its driver, the render node `/dev/dri/by-path/pci-0000:00:02.0-render`, `vainfo`, Jellyfin's saved settings in `encoding.xml`, and real AV1 decode and transcode tests on short test clips (and on the trial movie once it exists). Results in `hw-1.txt` and `real-1.txt`.
- Every run: reads Jellyfin's newest ffmpeg logs and transcode reasons, so it records whether each recent play was a transcode, a remux or a direct play.
- Summary: `/var/lib/av1-trial-qsv/qsv-check.txt`.

**Report workflow:** `.github/workflows/av1-trial-report.yml` (manual run, on the self-hosted runner) prints all of the above, because the runner cannot read the journal. That is why both folders are readable by everyone.

## Hook it up

- Needs `services/arr/media` and `services/arr/jellyfin` (build check).
- After the encode finishes, scan the Movies library in Jellyfin (Dashboard > Libraries) so the copy shows up as **AV1 Trial - (movie)**. See [Jellyfin](jellyfin.md).

## Use it

1. **See how far the encode is.** `out_time` is how far into the movie it has got. Check: the value grows between two runs.

```sh
tail -n 12 /var/lib/av1-trial/progress.txt
```

2. **Read the report.** Check: it ends with `Finished` when everything, VMAF included, is done. "The AV1 copy is ready to play" appears as soon as the encode is done.

```sh
cat /var/lib/av1-trial/report.txt
```

3. **Read the QuickSync result.**

```sh
cat /var/lib/av1-trial-qsv/qsv-check.txt
```

4. **Do the playback test** on each device (Fold 7, Minty, any TV or stick): follow `modules/services/arr/av1-trial/PLAYBACK-TEST.md`. It has the table of what each result means (device decoder, QuickSync, audio, subtitles, USB drive).
5. **Or print everything from GitHub** (starts the report workflow, which only reads):

```sh
gh workflow run av1-trial-report.yml
```

Then `gh run list --workflow av1-trial-report.yml --limit 1` and `gh run view --log` on that run.

## Start, stop, restart

Each asks for your password.

Stop the encode (the half-done `.encoding.mkv` stays in the trial folder; delete it by hand if you want):

```sh
sudo systemctl stop av1-trial-1.service
```

Run the QuickSync check now:

```sh
sudo systemctl start av1-trial-qsv.service
```

Stop the 5-minute checks until the next boot or deploy:

```sh
sudo systemctl stop av1-trial-qsv.timer
```

Starting `av1-trial-1.service` again after it finished does nothing (the `done-1` stamp). To really run it again, change the run id (see "Change its settings").

## Health and logs

```sh
systemctl list-units --all --no-pager 'av1-trial-*'
```

```sh
systemctl status av1-trial-1.service --no-pager
```

```sh
tail -n 40 /var/lib/av1-trial/service.log
```

```sh
ls -la /var/lib/av1-trial
```

```sh
systemctl list-timers av1-trial-qsv.timer --no-pager
```

```sh
nixctl logs av1-trial-qsv
```

```sh
ls /vault/media/library/movies | grep 'AV1 Trial'
```

## Turn it on or off for good

The line is `my.services.arr.av1-trial.enable = true;` in `hosts/nixos/default.nix`. Turn it off when the test is done; that stops the QuickSync check. The AV1 copy stays in the library until Riley says to remove it.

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
nixctl disable services/arr/av1-trial
```

3. Commit and push.

```sh
git commit -am "disable av1 trial"
```

```sh
git push
```

4. Check:

```sh
gh run list --workflow check.yml --limit 3
```

Then `systemctl list-timers av1-trial-qsv.timer --no-pager` shows no timer.

## Change its settings

Options, set in `hosts/nixos/default.nix` next to the enable line:

- `my.services.arr.av1-trial.runId = "2";` runs the trial again (lowercase letters, digits and `-` only).
- `my.services.arr.av1-trial.movie = "Title (Year)/file.mkv";` picks a movie, relative to `/vault/media/library/movies`. Empty picks one.
- `my.services.arr.av1-trial.preset` (0 to 13, default 4; lower is slower and slightly smaller).
- `my.services.arr.av1-trial.crf` (1 to 63, default 28; lower is bigger and better).

Commit and push on `staging`; the new run starts after Comin switches.

## Troubleshooting

| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Report says "No movie to test" | Game drive not mounted or no movie over an hour | `findmnt /vault/media` | Fix the mount ([Media layout](media-layout.md)) or set `movie` |
| "The movie set in Nix was not found" | Wrong `movie` path | `ls /vault/media/library/movies` | Fix the path, change `runId`, push |
| Says "already ran" and does nothing | `done-1` exists | `ls -la /var/lib/av1-trial` | Change `runId` to run again |
| Encode stopped halfway | Drive unplugged or the unit was stopped (it is tied to the media folders) | `systemctl status av1-trial-1.service --no-pager` | Change `runId` to start over |
| QuickSync check shows failures | iGPU, driver or render node problem | `cat /var/lib/av1-trial-qsv/qsv-check.txt` | It names the part; see [Jellyfin](jellyfin.md) |
| AV1 copy not in Jellyfin | Library not rescanned | `ls /vault/media/library/movies \| grep 'AV1 Trial'` | Scan the Movies library |

## Remove it

1. Turn it off as above.
2. To delete the code: remove the `modules/services/arr/av1-trial/` folder, its line in `hosts/nixos/default.nix`, and `.github/workflows/av1-trial-report.yml`. Run `nixctl check`, then commit and push.
3. What stays: `/var/lib/av1-trial`, `/var/lib/av1-trial-qsv`, and the AV1 copy in `/vault/media/library/movies/AV1 Trial - <movie>/`. Delete those by hand only when Riley decides to.
4. To get it back: restore the folder from Git and turn it on; with the `done-1` stamp still present, change `runId` for a new run.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
