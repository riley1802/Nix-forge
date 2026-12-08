# AV1 loop

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/arr/av1-loop/av1-loop.nix` · **Last checked:** 2026-12-08

Converts the movie library to AV1 on the CPU, one movie at a time, so it takes less disk space. Each new file is checked against the original first. Only when every check passes does the new file replace the original, under the same file name.

> **Originals are deleted permanently.** There is no hold folder and no undo. Riley picked "delete right away" on Dec 8 2026. The checks below are what stands between a bad encode and a lost movie. A movie that fails any check is left exactly as it was. If a converted movie turns out bad later, the only fix is to have Radarr download it again.

## At a glance
| | |
|---|---|
| Address | none (background job) |
| Local port | none |
| Units | `av1-loop.service` (the loop), `av1-loop.timer` (starts it every hour) |
| Config | `modules/services/arr/av1-loop/av1-loop.nix`, `loop.sh`; the switch in `hosts/nixos/default.nix` |
| Data | `/var/lib/av1-loop` (lists, status, log); `/vault/media/.av1-loop` (the encode in progress) |
| Secrets | none of its own; it borrows the ntfy publisher token from `/run/agenix/ntfy-passwords` for failure alerts |

## How it's set up

Source files: `modules/services/arr/av1-loop/av1-loop.nix`, `loop.sh` in the same folder, `.github/workflows/av1-loop-report.yml`, `hosts/nixos/default.nix`.

**Settings (Riley's picks, Dec 8 2026)**

| Setting | Value | Why |
|---|---|---|
| Encoder | SVT-AV1, preset 4, 10-bit | Same as the AV1 trial, which did Corpse Bride (77 min) in 30 minutes |
| Quality | CRF 26 | One step better than the trial's 28. Not measured on his movies; the trial's 28 gave 27% smaller files |
| Which movies | video in h264 or VC-1, file larger than 300 MB | HEVC and AV1 are left alone; extras and samples are skipped |
| When | only starts a movie from 4 AM to 2 PM (desktop time, Central) | A movie started at 1:59 PM is finished, not cut off |
| Test limit | stops after 2 movies in total | The first run is a test; set `limit = 0` to do the rest |
| Originals | replaced (deleted) once the checks pass | |

**What one run does**

1. Takes the lock (`/var/lib/av1-loop/lock`), so only one run encodes at a time. The hourly timer starting it while it is busy does nothing.
2. Finishes or undoes a swap that a crash cut off (see "Crashes and reboots").
3. Lists every movie left: `.mkv`, `.mp4` or `.m4v`, over 300 MB, not changed in the last hour (Radarr may still be importing it), main video in h264 or VC-1, not on the skip list. Movies with Dolby Vision go on the skip list instead, because AV1 would drop it. The list, biggest first, is written to `candidates.tsv`.
4. For each movie, biggest first, while inside the hours and under the limit:
   1. Encodes it into `/vault/media/.av1-loop/encoding-<n>.<ext>`. That folder is on the same drive as the library but outside it, so Jellyfin and Radarr never see half a file. Every audio track, subtitle, attachment (fonts), chapter and tag is copied unchanged. Only the main picture is re-encoded. MKV stays MKV and MP4 stays MP4.
   2. If ffmpeg reported any error while reading the original, the original is probably damaged. It is left alone and skipped, so Radarr can fetch a good copy.
   3. Checks the new file (next section).
   4. Makes sure Radarr did not replace the original during the encode (same size and modification time as when it started). If it did, the new file is dropped and the movie is looked at again on the next run.
   5. Renames the new file over the original in one step. This is the moment the original is deleted. The file keeps the exact path Radarr knows. Its date becomes the day it was converted: through the media view every file shows as rileyt's, and only a file's owner may set its date.
5. Writes `done.tsv`, `status.txt` and `service.log` as it goes.

**The checks before a swap.** All of them must pass:

- Same length as the original, within 1 second.
- Same number of video, audio, subtitle and attachment tracks.
- The main video is AV1.
- A full decode of every picture and sound track, start to finish, prints no error.
- At least 5% smaller than the original. If not, there is no point, so it is skipped.

**The skip list (`skip.tsv`).** A movie goes on it when its encode fails, it fails a check, the original has read errors, it has Dolby Vision, or its encode was cut off by a crash twice in a row. It is never tried again. The entry is tied to the file's size, so if Radarr replaces the movie with a new download, the new file is looked at again.

**Crashes and reboots**

- A normal stop (deploy, shutdown, `systemctl stop`) throws away the encode in progress. That movie starts over at the next run and does not count as a failure.
- A deploy never stops a run that is under way. New settings apply from the next run.
- An error in the loop itself stops the run and sends an alert that names the failing line. It does not count against the movie, which starts over at the next run.
- A power loss or kernel crash during an encode counts as one try (`cutoffs.tsv`). After 2 such tries the movie is skipped, so one movie that crashes the machine cannot loop forever.
- If the machine dies during the rename itself, `swap.journal` says which movie it was. The next run sees whether the rename happened and records it, or deletes the leftover new file. The original is never lost in between: the rename is a single step.
- The timer catches up after a reboot (15 minutes after boot, then hourly).

**Alerts.** Only on failure: a movie skipped (with the reason), damaged original, or the loop stopping with an error. They go to the ntfy topic `movies` (the same one Radarr uses). A good run sends nothing.

**Priority.** Runs as user `av1-loop` in group `media`, at the lowest CPU and disk priority (`Nice=19`, batch CPU, idle disk), so Jellyfin, the desktop and games come first. The CPU still runs near 100% while it encodes.

## Hook it up

- Needs `services/arr/media` (the library mount) and `services/ntfy` (alerts). The build fails with a clear message if either is off.
- Nothing to set in Radarr or Jellyfin. Both pick up the new file on their next library scan or refresh. Until then, Radarr may still show the old size and codec.
- Check one thing in Radarr once: if a custom format or quality profile scores AV1 low or prefers x264, Radarr could see the converted file as worse and download the movie again. That would only cost bandwidth, but it would undo the saving. Settings > Profiles in Radarr shows this.

## Use it

It runs by itself. The first time, it converts 2 movies (the 2 biggest h264 or VC-1 files) and stops.

After those 2, play both in Jellyfin and check picture, sound and subtitles. Then turn the limit off: in `hosts/nixos/default.nix`, add

```nix
my.services.arr.av1-loop.limit = 0;
```

commit to staging and let the deploy run. The next hourly run carries on with the rest.

See what it did from GitHub: Actions > **av1-loop-report** > Run workflow. Or on the desktop:

```sh
cat /var/lib/av1-loop/status.txt
column -t -s $'\t' /var/lib/av1-loop/done.tsv
column -t -s $'\t' /var/lib/av1-loop/skip.tsv
```

## Start, stop, restart

Each asks for your password.

Start a run now (it still only starts a movie inside 4 AM to 2 PM):

```sh
pkexec systemctl start --no-block av1-loop.service
```

Stop the run that is under way (the movie in progress is thrown away and starts over next time; the original is untouched):

```sh
pkexec systemctl stop av1-loop.service
```

Pause it until the next boot or deploy (no new runs; also stop the service if one is under way):

```sh
pkexec systemctl stop av1-loop.timer
```

Start the hourly runs again:

```sh
pkexec systemctl start av1-loop.timer
```

## Health and logs

Is it running, and when does it run next?

```sh
systemctl status av1-loop.service --no-pager
systemctl list-timers av1-loop.timer --no-pager
```

What it is doing and how far the encode is (`out_time` is how far into the movie):

```sh
cat /var/lib/av1-loop/status.txt
grep -E 'out_time=|speed=' /var/lib/av1-loop/progress.txt | tail -n 2
```

Its log (also in the journal):

```sh
tail -n 40 /var/lib/av1-loop/service.log
journalctl -u av1-loop.service -n 50 --no-pager
```

Space saved so far:

```sh
awk -F'\t' '$4 != "?" {n++; o += $4; a += $5} END {printf "%d movies, %d MiB -> %d MiB\n", n, o, a}' /var/lib/av1-loop/done.tsv
```

**Files in `/var/lib/av1-loop`**

| File | What |
|---|---|
| `done.tsv` | Converted: date, file, old codec, old MiB, new MiB, minutes |
| `skip.tsv` | Never tried again: date, file, size in bytes, reason |
| `cutoffs.tsv` | Encodes cut off by a crash: file, size, count |
| `candidates.tsv` | What is left, biggest first: file, codec, MiB |
| `status.txt` | What it is doing now |
| `progress.txt` | ffmpeg's progress for the current encode |
| `service.log` | Everything it logged |
| `swap.journal` | Only exists during a rename |

## Turn it on or off for good

In `hosts/nixos/default.nix`:

```nix
my.services.arr.av1-loop.enable = true;   # or false
```

Turning it off removes the unit and timer. The lists in `/var/lib/av1-loop` stay. Movies already converted stay AV1; there is no way to get the originals back.

## Change its settings

All in `hosts/nixos/default.nix`, next to the `enable` line:

| Option | Default | Example |
|---|---|---|
| `my.services.arr.av1-loop.limit` | `2` | `0` for no limit |
| `my.services.arr.av1-loop.hours` | `"04-14"` | `""` for any hour; `"22-06"` for overnight |
| `my.services.arr.av1-loop.crf` | `26` | `28` for smaller files |
| `my.services.arr.av1-loop.preset` | `4` | `6` for faster encodes, a little bigger |
| `my.services.arr.av1-loop.codecs` | `[ "h264" "vc1" ]` | `[ "h264" "vc1" "hevc" ]` |
| `my.services.arr.av1-loop.minSize` | `"300M"` | `"1G"` |
| `my.services.arr.av1-loop.ntfyTopic` | `"movies"` | `"deploy"` |

A change applies from the next run, never to one under way.

To retry a skipped movie, delete its line from the skip list (the file belongs to the `av1-loop` user):

```sh
pkexec nano /var/lib/av1-loop/skip.tsv
```

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `status.txt` says "waiting for the hours 04-14" | Normal outside 4 AM to 2 PM. It starts at the next hourly run inside the window. |
| `status.txt` says "paused: limit of 2 reached" | The test limit. Set `limit = 0` (see "Use it"). |
| "0 movies left to convert" but movies are still h264 | Check `skip.tsv` for them. Files under 300 MB or changed in the last hour are also left out. Is the game drive mounted (`ls /vault/media/library/movies`)? |
| A movie on the skip list with "not smaller" | AV1 at CRF 26 did not save 5%. Usually an already small file. Nothing to do. |
| "the original has read errors" | The original is damaged. In Radarr, search for the movie again to replace it. |
| "length differs" or "track counts differ" | The encode came out wrong. The original is untouched. Tell Claude the line from `skip.tsv`. |
| ntfy alert "AV1 loop stopped with an error" | The body has the last log lines, including an `error: line N` line naming the command that failed. `journalctl -u av1-loop.service -n 80 --no-pager` has more. The next hourly run starts the movie over. The original is untouched unless the log says "original replaced". |
| Radarr wants to download a converted movie again | A custom format or profile scores AV1 below the old file. See "Hook it up". |
| Jellyfin stutters on a converted movie | The device may not decode AV1 itself and Jellyfin transcodes it. See the playback test in `modules/services/arr/av1-trial/PLAYBACK-TEST.md`. |

## Remove it

Set `my.services.arr.av1-loop.enable = false;` (or delete the line), commit, deploy. Then, if you want, delete its leftovers:

```sh
pkexec rm -r /var/lib/av1-loop /vault/media/.av1-loop
```

## Tested

- 2026-12-08, in Claude's sandbox on small test clips (not on the desktop): MKV with 2 audio tracks and subtitles, and MP4 with mov_text subtitles, converted with every track kept. An already-AV1 file was left alone. A damaged file, a file that would not shrink, and a file with 2 crash tries were all skipped with the right reason and left unchanged. The 4 AM to 2 PM window, the limit, a stop during an encode (no try counted, original untouched) and both swap-recovery cases behaved as described.
- 2026-12-08, first run on the desktop: Avatar: Fire and Ash (43 GB) encoded and passed every check, then stopped with exit 1 at the swap, before the rename, so the original was untouched. Cause: copying the original's date onto the new file (`touch -r`) is refused through the bindfs view, because every file there shows as owned by rileyt. Reproduced in Claude's sandbox through a bindfs mount with the desktop's options, run as a media-group user: the old script stopped the same way, the fixed one converted the test file. A forced error at the swap was logged with its line, did not count as a try, and the next run cleaned up and converted the file.
- The first 2 real movies after this fix are the desktop test.
