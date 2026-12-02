# Cassini hub WebSocket protocol (section 1)

One WebSocket per app, `ws://<hub>/v1/ws`. Every frame is one JSON object
with a `type`. Ids are UUID strings. Sign-in comes in a later change; until
then the hub listens on the desktop's loopback only.

## On connect

The hub sends `ready` straight away, from state it already holds:

```json
{"type": "ready", "hub": "ok", "flint": "asleep", "auto_phone_model": "fast", "server_ms": 0.4}
```

`flint` is one of `ready`, `asleep`, `loading`, `busy`, `unreachable`,
`not_configured`, `unknown`. It changes later as `flint.state` events.

## App to hub

| type | fields | meaning |
|---|---|---|
| `chat.send` | `client_id` (the app's own id for this message, for resends), `text`, optional `chat_id` (omit for a new chat), optional `mode` | one of Riley's messages |
| `chat.mode` | `chat_id`, `mode` | the per-chat switch |
| `phone.reply` | `reply_to` (the hub's id of Riley's message), `model` (`fast`/`smart`), `text` | the phone model's answer |
| `ping` | optional `t` | answered with `pong` and the same `t` |

`mode` is `auto`, `fast`, `smart` or `flint`. A new chat starts on `auto`.
A `chat.send` with a `mode` also sets the chat's switch; without one, the
chat's own switch is used.

Resending a `chat.send` with the same `client_id` (after a dropped
connection) is safe: the hub answers the same `chat.ack` with
`"duplicate": true` and does nothing again.

## Hub to app

| type | fields | meaning |
|---|---|---|
| `chat.ack` | `client_id`, `chat_id`, `message_id`, `route` (`phone`/`flint`), `model` (`fast`/`smart`/null), `route_by` (`router`/`riley`) | stored, and where it goes. `route: phone` means: answer it on the phone with `model`, then send `phone.reply` |
| `chat.message` | as `chat.ack` plus `text` | another device sent a message |
| `flint.stage` | `message_id`, `stage`, (`position` when queued) | see below |
| `chat.delta` | `message_id`, `text` | the next piece of Flint's answer |
| `chat.reply` | `chat_id`, `reply_to`, `message_id`, `author` (`flint`/`phone-fast`/`phone-smart`), `text` | a finished answer, to every connected device |
| `chat.mode` | `chat_id`, `mode` | a chat's switch changed |
| `flint.state` | `state` | Flint's state changed |
| `chat.error` | `text`, and `client_id` or `message_id`, `chat_id` | something went wrong; `text` is written to be shown to Riley as is |
| `error` | `for`, `client_id`, `text` | the app sent something the hub can't take |

## Flint's stages

In order, each one only when the hub saw it happen:

| stage | seen when | show |
|---|---|---|
| `queued` | another job is using Flint (`position` 1 is "you're next") | Queued, you're next |
| `starting` | the hub is asking Minty for Flint | Starting |
| `server_up` | llama-server on Minty answered | Server up |
| `loading` | llama-server said the model was asleep or still loading | Loading model |
| `ready` | the first piece of the answer arrived | Ready |
| `thinking` | Flint is reasoning (the reasoning text isn't sent) | Thinking |
| `writing` | Flint is writing; `chat.delta` follows | (the text itself) |

When Flint is already loaded, `loading` is skipped. If Minty doesn't
answer within 30 s, `chat.error` says so.
