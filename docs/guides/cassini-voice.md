# Voice (tap to talk)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/jarvis-hub/jarvis-hub.nix` · **App:** Cassini 0.4.0

Tap the orb in the Cassini app. The phone records, the desktop turns that into words, the hub answers as a normal chat message, and the reply is spoken back on the phone that tapped.

## At a glance

| | |
|---|---|
| Speech-to-text | `http://127.0.0.1:8089` (`nemotron-speech.service`). Live socket `ws://127.0.0.1:8089/v1/audio/transcriptions/realtime` |
| Voice | `http://127.0.0.1:8092` (`jarvis-voice.service`). `POST /v1/audio/speech` |
| Hub | `http://127.0.0.1:8093` (`jarvis-hub.service`). The app uses `wss://nixos.taile9f484.ts.net:8443/v1/ws` |
| Env | `JARVIS_STT_URL=http://127.0.0.1:8089`, `JARVIS_TTS_URL=http://127.0.0.1:8092` on `jarvis-hub.service` |
| Code | Cassini `backend/hub` (pinned in `jarvis-hub.nix`) and the app. The messages are in Cassini's `backend/hub/PROTOCOL.md`, section Voice |
| Logs | `journalctl -u nemotron-speech.service`, `journalctl -u jarvis-voice.service`, `journalctl -u jarvis-hub.service` |

## How a turn flows

1. You tap the orb. The phone asks for the microphone the first time. If you refuse, it shows one line telling you the mic is off and to allow it in Settings.
2. The phone sends `voice.start`. That phone becomes the voice device. A later tap on another signed-in phone moves it. Only that phone hears the spoken reply. Every phone still gets the text.
3. The phone records 16 kHz mono and encodes Opus at 24 kbit/s, 20 ms packets. Each packet is a binary WebSocket frame. The words it has heard so far show under the orb (`voice.partial`). They can change while you are still talking.
4. The turn ends when you tap the orb again, or after 3 seconds of quiet (`SILENCE_END_MS` in the app). The phone sends `voice.stop`.
5. The hub forwards the packets to speech-to-text, then sends `voice.final` and treats that text like a typed `chat.send` (same ack, routing, and duplicate handling). There is no confirm step.
6. As the reply is written, each finished sentence goes to the voice service (`response_format: opus`) and comes back as `voice.say` (`seq` 0, 1, 2, …, `last: true` on the final sentence). The phone plays them in order. A decimal such as 3.5, and `Mr.` `Dr.` `e.g.` `i.e.`, do not end a sentence. A code block is not spoken: the hub says "I put the code on screen." once.
7. Tapping the orb while Cassini is talking sends `voice.hush`, stops playback, and opens the mic. The text reply keeps going.
8. If the socket drops while you are still talking, the phone keeps recording. When you stop (tap or 3 seconds of quiet) and the app is signed in again, it sends `voice.clip`: every packet from that turn, base64, instead of the live stream.

## Env vars

Set on `jarvis-hub.service` in `modules/services/jarvis-hub/jarvis-hub.nix`:

| Variable | Value | What it is |
|---|---|---|
| `JARVIS_STT_URL` | `http://127.0.0.1:8089` | Nemotron Speech. The hub opens `…/v1/audio/transcriptions/realtime` |
| `JARVIS_TTS_URL` | `http://127.0.0.1:8092` | Chatterbox. The hub posts `…/v1/audio/speech` with `response_format: opus` |

The defaults in the hub code are those same addresses. The unit sets them so a later move of either service is a one-line change here.

The hub `After=` and `Wants=` `nemotron-speech.service` and `jarvis-voice.service`. It does not `Require=` them, so the hub still starts when either is down.

## What each voice.error means

The `text` is shown in the app as written. `reason` is the short name.

| reason | When | Chat message |
|---|---|---|
| `busy` | Speech-to-text already has a stream. It takes one at a time | Nothing is sent |
| `stt_down` | Speech-to-text is not answering, not ready, or no final within 10 seconds | Nothing is sent |
| `empty` | The final transcript is empty | Nothing is sent |
| `tts_down` | The voice service is down or refuses a sentence | The text reply still arrives. This error is sent once |

## Run the live check

On the desktop, from a Cassini checkout. The PIN is the hub PIN. Put it in the environment. Do not pass it on the command line. The script does not print it.

```sh
export CASSINI_PIN='your pin'
nix-shell -p "python3.withPackages (ps: [ ps.av ps.websockets ps.httpx ])" --run 'python3 backend/hub/tools/voice-check.py'
```

It asks the voice service to say "What time is it in Canyon, Texas?", splits that Ogg into raw Opus packets, then runs two turns: streamed, then the same packets as `voice.clip`. For each it prints the final text, whether it contains "Canyon", how long the final took, how many `voice.say` parts arrived, and whether the last one had `last: true`. Exit code 0 only if both turns pass.

`PyAV` is only for that script. It is not a dependency of the hub.

## Start, stop, check

These ask for your password.

```sh
pkexec systemctl start nemotron-speech.service
pkexec systemctl start jarvis-voice.service
pkexec systemctl start jarvis-hub.service
```

```sh
pkexec systemctl stop jarvis-hub.service
pkexec systemctl stop jarvis-voice.service
pkexec systemctl stop nemotron-speech.service
```

```sh
pkexec systemctl restart nemotron-speech.service
pkexec systemctl restart jarvis-voice.service
pkexec systemctl restart jarvis-hub.service
```

Check:

```sh
systemctl status nemotron-speech.service --no-pager
systemctl status jarvis-voice.service --no-pager
systemctl status jarvis-hub.service --no-pager
curl -s http://127.0.0.1:8089/health
curl -s http://127.0.0.1:8092/health
curl -s http://127.0.0.1:8093/v1/health
```

`GET /health` on the voice service is 503 while the model is still loading, and 200 once it is ready. Speech-to-text's `/health` is 200 while it is up; `/ready` is 503 until the model is loaded. The hub's `/v1/health` is 200 when the hub itself is up, even if speech or voice is down.

## Logs

```sh
journalctl -u nemotron-speech.service -n 80 --no-pager
journalctl -u jarvis-voice.service -n 80 --no-pager
journalctl -u jarvis-hub.service -n 80 --no-pager
```

Speech-to-text prints one line per stream (`text=…`). The voice service prints one line per sentence it spoke. The hub's own log is the unit journal (uvicorn).

Follow one of them:

```sh
journalctl -u jarvis-hub.service -f
```
