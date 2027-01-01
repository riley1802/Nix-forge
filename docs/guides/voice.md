# Voice assistant

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/apps/voice/voice.nix` · **Last checked:** 2026-12-31

This is what the Echo Dot uses to hear, think and talk. You speak to the Dot, Home Assistant passes the sound to this desktop, and the answer comes back out of the Dot. No sound and no words leave your house.

## At a glance
| | |
|---|---|
| Ears | Moonshine, English, medium streaming model. Unit `moonshine.service`, `127.0.0.1:10300` |
| Brain | Your desktop Qwen4 on the RTX 3050, through `qwen4-bridge.service`, `127.0.0.1:8092` |
| Voice | Piper, the `en_US-ryan-high` voice (a man, US English). Unit `wyoming-piper-ryan.service`, `127.0.0.1:10200` |
| Config | `modules/apps/voice/` |
| Data | none worth keeping. Other Piper voices you try land in `/var/lib/wyoming/piper` |
| Secrets | Qwen4's key, the same one as before (`secrets/cassini-hub-polystrata.age`). Home Assistant never sees it |

## How a question travels
1. The Dot hears its wake word and sends what you say to Home Assistant.
2. **Moonshine** turns it into text. It works while you're still talking, so little is left to do when you stop.
3. Home Assistant answers simple house commands itself, like "turn off the office light". Everything else goes to **Qwen4**.
4. **Piper** says the answer, starting as soon as the first sentence is ready.

## How it's set up
- **Processor only:** Moonshine and Piper never touch a graphics card. Qwen4 stays on the 3050.
- **Qwen4 answers without thinking first**, for the Dot only. Home Assistant has no switch for that, so a small bridge adds it to each question. Chat, coding agents and everything else that uses Qwen4 see no change.
- **First question after a while:** Qwen4 leaves the card after 30 idle minutes and needs about 7 to 14 seconds to come back. House commands don't wait for it.
- **Who can reach it:** only programs on this desktop. None of the three has a password, so they listen on `127.0.0.1` only. That also means any program here can ask Qwen4 through the bridge without the key.
- **Not in the logs:** none of them writes down what was said. Home Assistant keeps its own last few conversations for its **Debug** view.
- **Pinned:** Moonshine 0.1.6, its model and the Piper voice are fixed by checksum. They change only when someone changes the repo.
- **Home Assistant was connected by itself.** A small add-on (`modules/apps/voice/home_assistant`) added the three and picked them, once. It does nothing while the assistant already has ears or a voice, so what you choose on the page stays.

## Use it
Say the Dot's wake word, then ask. To try it without the Dot, open Home Assistant, tap the **Assist** icon at the top right and type.

### Change the voice
1. Listen to samples at https://rhasspy.github.io/piper-samples/ and note a name, like `en_US-joe-medium`.
2. In Home Assistant open **Settings**, **Voice assistants**, **Home Assistant**, and pick it under **Voice**.
   Check: press the play button next to it. The first time takes longer, because Piper downloads that voice.

### Change how it talks
**Settings**, **Devices & services**, **llama.cpp**, the gear next to **Qwen4**: **Instructions** is what Qwen4 is told before every question. It asks for one or two short sentences.

### Change what's used
**Settings**, **Voice assistants**, **Home Assistant** has one menu each for **Conversation agent**, **Speech-to-text** and **Text-to-speech**.

## Test and time it
This runs the whole way on this desktop and prints the times. It plays nothing and needs no password.
```sh
voice-check
```
Only the ears and the voice, without waking Qwen4:
```sh
voice-check --no-brain
```
Your own recording, as a WAV file:
```sh
voice-check --no-brain --wav recording.wav
```

## Start, stop, restart
Each asks for your password.
```sh
pkexec systemctl restart moonshine.service wyoming-piper-ryan.service qwen4-bridge.service
```
```sh
pkexec systemctl stop moonshine.service wyoming-piper-ryan.service qwen4-bridge.service
```

## Health and logs
```sh
systemctl status moonshine wyoming-piper-ryan qwen4-bridge --no-pager
```
```sh
journalctl -u moonshine -u wyoming-piper-ryan -u qwen4-bridge -b -n 50 --no-pager
```
Your phone also gets an ntfy `uptime` alert if the bridge stops answering.

## Troubleshooting
| What you see | Likely cause | Fix |
|---|---|---|
| The Dot says nothing after you ask | One of the three isn't running, or the Dot can't fetch its sound | `voice-check`. If that works, see the Dot row in [Home Assistant](home-assistant.md#troubleshooting) |
| A long wait, then a good answer | Qwen4 had left the card | Ask again. The next ones are quick |
| It hears the wrong words | Noise, distance or a name it doesn't know | **Settings**, **Voice assistants**, the three dots, **Debug** shows what it heard |
| `voice-check` says Qwen4 didn't answer | Qwen4 is off | [Qwen4 on the desktop](qwen4-desktop.md) |
| **Speech-to-text** is empty in Home Assistant | The servers weren't up when it first tried | `pkexec systemctl restart home-assistant.service`, then give it a minute |

## Turn it on or off for good
In `hosts/nixos/default.nix`:
```
my.apps.voice.enable = true;
```
Set it to `false` and deploy: [GitOps and deploys](gitops-and-deploys.md). Then delete the **Wyoming** and **llama.cpp** entries in Home Assistant under **Devices & services**, or it shows them as failed.

## Why these three
Your picks on Dec 31, 2026, as a test. If Moonshine had failed the check below, the plan was Parakeet, through NixOS's own faster-whisper module.
- **Moonshine's server is our own** (about 150 lines). The ready-made one is a container with an older Moonshine, tested only in German.
- **The voice** was trained on recordings that are licensed for non-commercial use. That's fine at home.

## Tested
On Dec 31, 2026, before the first deploy, in a test machine running on this desktop's own processor (Core Ultra 7 265K, 4 cores lent to it). `checks/voice.nix` repeats all of it on every change.
- **Real speech:** a person reading 44 seconds of *A Tale of Two Cities*. Moonshine got 114 of 119 words right (4.2% wrong, limit 8%).
- **House questions**, said by Piper, heard by Moonshine: four of four understood. The only difference was "20" for "twenty".
- **Speed:** the text was ready 0.4 to 0.7 seconds after the end of a question. Piper's first sound took 0.4 to 0.7 seconds more.
- **Memory:** 935 MB for Moonshine, 400 MB for Piper, 42 MB for the bridge.
- **Kept in:** all three answer on `127.0.0.1` only, a web page can't use the bridge, and nothing that was said was in the log.
- **Home Assistant** picked all three by itself, and a voice changed by hand was still there after a restart.

**Not tested:** your own voice, the Dot's microphone, speaker and wake word, and the real Qwen4's speed on this route (a stand-in answered). `voice-check` measures that last one.
