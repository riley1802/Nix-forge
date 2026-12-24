---
name: "desktop-ai-services"
description: "Use when a task involves the AI and automation services on Riley's NixOS desktop: SearXNG search, Crawl4AI or n8n."
---

# AI and automation services on the desktop

All run on `nixos`, listen on `127.0.0.1`, and are reachable from the tailnet at `https://nixos.taile9f484.ts.net:PORT` where a port is listed with HTTPS. Change any of them only through Nix-forge (skill `nix-forge-changes`). Restarts are `pkexec systemctl restart UNIT` on the desktop, which asks Riley's password: from Minty or at night, write the command in your report instead.

| Service | Unit | Port | Health / use |
| --- | --- | --- | --- |
| SearXNG search | `searx` | 8888 HTTPS | `curl -s http://127.0.0.1:8888/healthz`; JSON on, no sign-in: `/search?q=WORDS&format=json`. |
| Crawl4AI (page to Markdown) | `podman-crawl4ai` | 11235 HTTPS | `curl -s http://127.0.0.1:11235/health`. Every other call needs the token in `/var/lib/crawl4ai/env` (root-only; never print it). |
| T3 Code (agents control plane, Qwen4 through OpenCode) | `t3code` (a user unit: `systemctl --user`) | 3773 HTTPS | `curl -s http://127.0.0.1:3773/.well-known/t3/environment`. Sign in by pairing: `t3code-pair`. Guide: `docs/guides/t3code.md`. |
| n8n | `n8n` | 5678 HTTPS | Editor at the loopback URL. Workflows exported nightly at 04:00 (`n8n-export`), kept 30 nights. |

Removed on purpose (Dec 21, 2026): Nod, OpenHands, Nemotron and Fluid speech-to-text, Spark (llama.cpp, 8083), the Pi coding agent; and in the Dec 2026 cleanup nixctl-bridge, homelab-ask-bot and the desktop's Qwen Code (Minty's Qwen Code stays). Dec 22, 2026: Cassini and everything that was only its own (hub, Chatterbox voice, message router, MiniCPM-OCR, Harrier embeddings, Qwen3 re-ranker). Don't bring them back or start any other llama.cpp server on the desktop: the GPUs are small (6 GB each, and the RTX 3050 drives the screen). The local models live on Minty (skill `local-models`).

## Who uses what

- Search and reading pages for an agent: SearXNG first, then Crawl4AI for the pages worth reading.

## Gotchas

- n8n's editor base URL stays the loopback address on purpose (Spotify sign-in rejects the tailnet name).

Details: `~/Nix-forge/docs/master-user-guide.md` (each service's section) and `docs/guides/<service>.md`.
