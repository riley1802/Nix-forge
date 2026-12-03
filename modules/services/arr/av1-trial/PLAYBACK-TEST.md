# AV1 playback test

This finds where AV1 playback trouble comes from: the device's decoder,
Jellyfin converting the video on the fly (transcoding), or the file itself.
It uses the clips that `av1-trial.nix` puts in the movie library.

## Before you start

1. Check that the trial has finished. The `av1-trial-report` workflow prints
   the report, or Claude reads it for you.
2. In Jellyfin, go to **Dashboard > Libraries** and scan the Movies library.
   Each tested movie shows up once as **AV1 Trial - (movie name)**, with a
   version picker: **original**, **AV1 crf24** and **AV1 crf30**.
3. Keep a second screen (or a computer) on Jellyfin's main **Dashboard**
   page. Its list of active devices shows, for each one that is playing,
   whether it is **direct playing** or **transcoding**; the info icon on a
   transcoding device gives the reason.

## On each device

Do this on the Fold 7, on Minty, and on any TV or streaming stick you watch
on. Use the Jellyfin app you normally use there, at its default settings.

For each trial movie, play the three versions one after another, subtitles
off, for about a minute each, and skip ahead once in each. Write down:

- **Play method:** Direct play or Transcoding, from the Dashboard. If it
  says Transcoding, write down the reason it gives (for example "video codec
  not supported", "audio codec not supported", "container", "bitrate").
- **Smoothness:** smooth, or stutters and drops frames.
- **Start time and seeking:** quick, or slow to start or to resume after a
  skip.

Then play one AV1 version once more **with subtitles on**, and check the
play method again. (A clip has the same subtitle tracks as its movie, when
the movie is an MKV with subtitles inside it.)

## What the results mean

| What you see | Where the problem is | Fix |
| --- | --- | --- |
| Original smooth, AV1 **direct play** stutters | The device decodes AV1 too slowly (no hardware AV1 decoder, or the app uses software) | Keep HEVC for that device, or turn on hardware decoding in the app if it has the option |
| AV1 is **transcoded**, reason "video codec" | The app tells Jellyfin it cannot play AV1 | An app setting or a different app; the file is fine |
| AV1 is **transcoded**, reason "audio" or "container" | Not AV1 at all: the audio track or the container | The loop should also convert that audio (to AAC or Opus) or keep MKV/MP4 as the device needs |
| Smooth without subtitles, **transcoded and stuttering with them on** | Image subtitles (PGS) are burned into the picture on the server, which forces a full re-encode | Use text subtitles (SRT) where Bazarr can get them, or a client that renders PGS itself |
| Original **and** AV1 stutter while transcoding | The server's on-the-fly conversion or the USB game drive, not the AV1 file | Avoid the transcode; the known USB-bus stall is in `nix-agent.md` |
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

## Afterwards

The trial folders stay in the library until you say to remove them; they
are only a few hundred MB.
