# Voice (tap to talk)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/jarvis-hub/jarvis-hub.nix` · **App:** Cassini 0.4.0

Tap the orb in the Cassini app. The phone turns what you say into text itself (Moonshine), the hub answers as a normal chat message, and the reply is spoken back on the phone that tapped.

**Desktop speech-to-text is gone.** Nemotron was switched off on Dec 19, 2026 and removed on Dec 21. Only Cassini 0.5.1 and older sent audio to the desktop; those versions now get `stt_down`. Update the app.

## At a glance

| | |
|---|---|
| Speech-to-text | on the phone (Moonshine) |
| Voice | `http://127.0.0.1:8092` (`jarvis-voice.service`). `POST /v1/audio/speech` |
| Hub | `http://127.0.0.1:8093` (`jarvis-hub.service`). The app uses `wss://nixos.taile9f484.ts.net:8443/v1/ws` |
| Env | `JARVIS_TTS_URL=http://127.0.0.1:8092` on `jarvis-hub.service` |
| Code | Cassini `backend/hub` (pinned in `jarvis-hub.nix`) and the app. The messages are in Cassini's `backend/hub/PROTOCOL.md`, section Voice |
| Logs | `journalctl -u jarvis-voice.service`, `journalctl -u jarvis-hub.service` |

## How a turn flows

1. You tap the orb. The phone asks for the microphone the first time. If you refuse, it shows one line telling you the mic is off and to allow it in Settings.
2. The phone turns your words into text on the phone. The turn ends when you tap the orb again, or after 3 seconds of quiet (`SILENCE_END_MS` in the app).
3. The phone sends the finished text to the hub as `voice.text`, and that phone becomes the voice device: only it hears the spoken reply. Every phone still gets the text.
4. The hub treats it like a typed message (same ack, routing and duplicate handling). There is no confirm step.
5. As the reply is written, each finished sentence goes to the voice service (`response_format: opus`) and comes back as `voice.say` (`seq` 0, 1, 2, …, `last: true` on the final sentence). The phone plays them in order. A decimal such as 3.5, and `Mr.` `Dr.` `e.g.` `i.e.`, do not end a sentence. A code block is not spoken: the hub says "I put the code on screen." once.
6. Tapping the orb while Cassini is talking sends `voice.hush`, stops playback, and opens the mic. The text reply keeps going.

## Env vars

Set on `jarvis-hub.service` in `modules/services/jarvis-hub/jarvis-hub.nix`:

| Variable | Value | What it is |
|---|---|---|
| `JARVIS_STT_URL` | `http://127.0.0.1:8089` | Nothing listens there any more. Only used when an old app streams audio, which then gets `stt_down` |
| `JARVIS_TTS_URL` | `http://127.0.0.1:8092` | Chatterbox. The hub posts `…/v1/audio/speech` with `response_format: opus` |

The defaults in the hub code are those same addresses. The unit sets them so a later move of either service is a one-line change here.

The hub `After=` and `Wants=` `jarvis-voice.service`. It does not `Require=` it, so the hub still starts when the voice is down.

## What each voice.error means

The `text` is shown in the app as written. `reason` is the short name.

| reason | When | Chat message |
|---|---|---|
| `stt_down` | An old app (0.5.1 or older) sent audio, and the desktop has no speech-to-text | Nothing is sent. Update the app |
| `empty` | The text is empty | Nothing is sent |
| `tts_down` | The voice service is down or refuses a sentence | The text reply still arrives. This error is sent once |

## Start, stop, check

These ask for your password.

```sh
pkexec systemctl start jarvis-voice.service
pkexec systemctl start jarvis-hub.service
```

```sh
pkexec systemctl stop jarvis-hub.service
pkexec systemctl stop jarvis-voice.service
```

```sh
pkexec systemctl restart jarvis-voice.service
pkexec systemctl restart jarvis-hub.service
```

Check:

```sh
systemctl status jarvis-voice.service --no-pager
systemctl status jarvis-hub.service --no-pager
curl -s http://127.0.0.1:8092/health
curl -s http://127.0.0.1:8093/v1/health
```

`GET /health` on the voice service is 503 while the model is still loading, and 200 once it is ready. The hub's `/v1/health` is 200 when the hub itself is up, even if the voice is down.

## Logs

```sh
journalctl -u jarvis-voice.service -n 80 --no-pager
journalctl -u jarvis-hub.service -n 80 --no-pager
```

The voice service prints one line per sentence it spoke. The hub's own log is the unit journal (uvicorn).

Follow one of them:

```sh
journalctl -u jarvis-hub.service -f
```
