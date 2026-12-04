# AV1 playback test

This finds where AV1 playback trouble comes from: the device's own decoder,
Jellyfin converting the video on the fly (transcoding) on the Intel iGPU, or
something else in the file such as the audio or the subtitles. It uses the
whole-movie AV1 copy that `av1-trial.nix` makes, and its QuickSync check.

## Before you start

1. Check that the encode has finished. The `av1-trial-report` workflow
   prints it ("The AV1 copy is ready to play"), or Claude reads it for you.
2. In Jellyfin, go to **Dashboard > Libraries** and scan the Movies library.
   The copy shows up as its own movie, **AV1 Trial - (movie name)**, next to
   the original.
3. Keep a second screen (or a computer) on Jellyfin's main **Dashboard**
   page. Its list of active devices shows, for each one that is playing,
   whether it is **direct playing** or **transcoding**; the info icon on a
   transcoding device gives the reason.

## On each device

Do this on the Fold 7, on Minty, and on any TV or streaming stick you watch
on. Use the Jellyfin app you normally use there, at its default settings.

Play the original movie and then the AV1 copy, subtitles off, for a few
minutes each, and skip ahead twice in each. Write down:

- **Play method:** Direct play or Transcoding, from the Dashboard. If it
  says Transcoding, write down the reason it gives (for example "video codec
  not supported", "audio codec not supported", "container", "bitrate").
- **Smoothness:** smooth, or stutters and drops frames.
- **Start time and seeking:** quick, or slow to start or to resume after a
  skip.

Then play the AV1 copy once more **with subtitles on**, and check the play
method again. (The copy has the same subtitle tracks as the movie, when the
movie is an MKV with subtitles inside it.)

The QuickSync check notes, every 5 minutes, how Jellyfin served the latest
plays and why, so Claude can match it to what you saw.

## What the results mean

| What you see | Where the problem is | Fix |
| --- | --- | --- |
| Original smooth, AV1 **direct play** stutters | The device decodes AV1 too slowly (no hardware AV1 decoder, or the app uses software) | Keep HEVC for that device, or turn on hardware decoding in the app if it has the option |
| AV1 is **transcoded** and stutters, and the QuickSync check shows failures | QuickSync is not working, so Jellyfin falls back to the CPU or fails | Fix the iGPU setup (the check says which part) |
| AV1 is **transcoded**, reason "video codec", and plays smoothly | The app tells Jellyfin it cannot play AV1; QuickSync handles it | An app setting or a different app; the file is fine |
| AV1 is **transcoded**, reason "audio" or "container" | Not AV1 at all: the audio track or the container | The loop should also convert that audio (to AAC or Opus) or keep MKV/MP4 as the device needs |
| Smooth without subtitles, **transcoded and stuttering with them on** | Image subtitles (PGS) are burned into the picture on the server, which forces a full re-encode | Use text subtitles (SRT) where Bazarr can get them, or a client that renders PGS itself |
| Original **and** AV1 stutter while transcoding, QuickSync check fine | The USB game drive or the network, not the AV1 file | Avoid the transcode; the known USB-bus stall is in `nix-agent.md` |
| Everything direct plays smoothly | AV1 works on that device | Nothing to fix |

## What each device should be able to do

These are from the makers' spec pages; the test above is what counts.

- **Fold 7:** its Snapdragon has a hardware AV1 decoder, so AV1 should
  direct play in the Jellyfin Android app.
- **Minty:** the RTX 3070 Ti Laptop GPU and the Radeon 680M both have
  hardware AV1 decoders. Whether they are used depends on the app: a browser
  or Jellyfin Media Player may fall back to software decoding, which the
  6900HX handles at 1080p but can struggle with at 4K.
- **A TV or stick:** many from before about 2021 have no AV1 decoder at all.
- **The desktop's iGPU (for transcodes):** Intel lists AV1 hardware decode
  and encode for the Core Ultra 7 265K's graphics; the QuickSync check shows
  whether it works here.

## Afterwards

Set `my.services.arr.av1-trial.enable = false;` to stop the QuickSync check.
The AV1 copy stays in the library until you say to remove it.
