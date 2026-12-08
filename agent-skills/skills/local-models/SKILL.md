---
name: "local-models"
description: "Use when picking or calling one of Riley's local models (Qwen4, Qwen3.6, Flint), calling PolyStrata on Minty port 8090, choosing a context size, sending a picture, freeing GPU memory, or when a model request is slow, queued or gets 401. Also answers whether Flint is still in use."
---

# Local models (PolyStrata on Minty)

PolyStrata is the one model server. It runs on Minty as a user service and serves three models, **one loaded at a time**. Asking for another model queues the request, then PolyStrata swaps (about 7 to 14 s); switching context size is also a swap.

| Model | Exact name | Use it for | Context |
| --- | --- | --- | --- |
| Qwen4 | `qwen4-35b-a3b-ista-iq3xxs-q8t` | coding and development (the default) | add `-64k` `-128k` `-256k` `-512k` `-1m` |
| Qwen3.6 | `qwen3.6-35b-a3b-ud-q3_k_m` | prose: anything a person reads (reports, PR descriptions, messages); it also reads pictures | 128K; add `-32k` `-64k` `-128k` |
| Flint | `flint-40b-a2.5b-ud-q3_k_xl` | only when Riley asks for it; Cassini's hub hands it hard requests | add `-64k` `-128k` |

Flint is **not** retired. It is served and works. Older notes that say "Flint is retired" are wrong.

Long context is slow: a 480K-token prompt takes about 33 minutes to read on Qwen4. Past 512K is untested. Pick the smallest size that fits.

## Calling it

- On Minty: `http://127.0.0.1:8090`. From another tailnet machine: `https://rileys-minty.taile9f484.ts.net:8090`.
- OpenAI-style API under `/v1`. Key: `Authorization: Bearer $(cat ~/.config/polystrata/api-key)`. Read the key into the header like that; never print it.

```bash
K="$(cat ~/.config/polystrata/api-key)"
curl -s http://127.0.0.1:8090/v1/chat/completions -H "Authorization: Bearer $K" -H 'Content-Type: application/json' \
  -d '{"model":"qwen3.6-35b-a3b-ud-q3_k_m","messages":[{"role":"user","content":"Say hi in five words."}]}'
```

- Pictures: Qwen3.6 only, as an `image_url` part with a base64 `data:image/jpeg;base64,...` URL. About 20 to 25 s per picture.
- Qwen Code and opencode on Minty are already pointed at PolyStrata. In Qwen Code `/model` switches models; in opencode `/models`.

## Checking and freeing it (on Minty)

| What | Command |
| --- | --- |
| Up? which model is loaded? | `curl -s http://127.0.0.1:8090/health` (`"loaded":true/false`) |
| Busy or queued? | `curl -s http://127.0.0.1:8090/status` |
| Model list | `curl -s http://127.0.0.1:8090/v1/models -H "Authorization: Bearer $K"` |
| Free the GPU now | `curl -s -X POST http://127.0.0.1:8090/unload -H "Authorization: Bearer $K" -H 'Content-Type: application/json' -d '{}'` (it needs the JSON body) |
| Service | `systemctl --user status polystrata --no-pager`; log `journalctl --user -u polystrata -n 100` |

Riley set the idle unload himself; don't change it or re-test it.

## Gotchas

- Port 8080 on Minty is Open WebUI, not a model. The old Flint servers (`unsloth-flint`, `flint` user units) are stopped; don't start them, they fight PolyStrata for the GPU.
- First answer after an unload is slow: the model is loading. That's normal.
- A hanging request is usually the queue: another model is busy. Check `/status` before restarting anything.
- 401 means a wrong or missing key. Restarting PolyStrata (`systemctl --user restart polystrata`) drops whatever is loaded; only do it when it is actually broken, and say so in your report.

Full guide: `~/Nix-forge/docs/guides/polystrata.md`.
