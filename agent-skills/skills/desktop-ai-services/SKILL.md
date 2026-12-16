---
name: "desktop-ai-services"
description: "Use when a task involves the AI and automation services on Riley's NixOS desktop: the Cassini hub (jarvis-hub), Chatterbox voice, Nemotron speech-to-text, the message router, SearXNG search, Crawl4AI, n8n, Nod, nixctl-bridge, homelab-ask-bot, Spark or Pi, or the desktop's GPUs running out of memory."
---

# AI and automation services on the desktop

All run on `nixos`, listen on `127.0.0.1`, and are reachable from the tailnet at `https://nixos.taile9f484.ts.net:PORT` where a port is listed with HTTPS. Change any of them only through Nix-forge (skill `nix-forge-changes`). Restarts are `pkexec systemctl restart UNIT` on the desktop, which asks Riley's password: from Minty or at night, write the command in your report instead.

| Service | Unit | Port | Health / use |
| --- | --- | --- | --- |
| Cassini hub | `jarvis-hub` | 8443 HTTPS; app uses `wss://nixos.taile9f484.ts.net:8443/v1/ws` | `systemctl status jarvis-hub --no-pager`. FastAPI + Postgres with pgvector. Protocol: Cassini repo `backend/hub/PROTOCOL.md`. "Jarvis" in names means Cassini. |
| Chatterbox voice (TTS) | `jarvis-voice` | 8092 loopback | `curl -s http://127.0.0.1:8092/health`; OpenAI-style `POST /v1/audio/speech`. GTX 1660 SUPER, capped at 5,000 MiB. |
| Nemotron live speech-to-text | `nemotron-speech` | 8089 loopback | `curl -s http://127.0.0.1:8089/health`. NeMo 3.0.0 on the RTX 3050, capped at 3,072 MiB. |
| Message router | `message-router` | 8091 loopback | `curl -s http://127.0.0.1:8091/health`; `POST /route` answers `phone` or `flint`; `POST /feedback` stores a correction. Retrains 04:30 nightly. |
| SearXNG search | `searx` | 8888 HTTPS | `curl -s http://127.0.0.1:8888/healthz`; JSON on, no sign-in: `/search?q=WORDS&format=json`. |
| Crawl4AI (page to Markdown) | `podman-crawl4ai` | 11235 HTTPS | `curl -s http://127.0.0.1:11235/health`. Every other call needs the token in `/var/lib/crawl4ai/env` (root-only; never print it). |
| n8n | `n8n` | 5678 HTTPS | Editor at the loopback URL. Workflows exported nightly at 04:00 (`n8n-export`), kept 30 nights. |
| Nod (n8n Labs agent) | `nod-server` | 4310 HTTPS | `systemctl status nod-server --no-pager`. Secrets in `/var/lib/nod-server/secrets.env`; never print them. |
| nixctl-bridge | `nixctl-bridge` | 8094 loopback only | Discord operator for `nixctl`. Never publish it off loopback. |
| homelab-ask-bot | `homelab-ask-bot` | none | Discord DM bridge to n8n. |
| Qwen Code (desktop) | none | | `qwen` on the desktop talks to Qwen3.6 on Minty and has the phone tools. |

Switched **off** on purpose: Spark (llama.cpp, 8083), the Pi coding agent, Fluid Speech Pro. Don't turn them back on or start any other llama.cpp server on the desktop: the GPUs are full (6 GB each, the RTX 3050 also drives the screen). The local models live on Minty (skill `local-models`).

## Who uses what

- Search and reading pages for an agent: SearXNG first, then Crawl4AI for the pages worth reading. The overnight agent and the hub's research job use both.
- The Cassini app talks only to the hub. The hub uses the router to decide phone model or Flint.

## Gotchas

- GPU guards stop a service rather than starve the screen: if voice or speech won't start, check `nvidia-smi` for what holds the memory.
- n8n's editor base URL stays the loopback address on purpose (Spotify sign-in rejects the tailnet name).
- Changing the hub's protocol needs the hub, the app and both sides' tests in one PR (Cassini repo rules).

Details: `~/Nix-forge/docs/master-user-guide.md` (each service's section) and `docs/guides/<service>.md`.
