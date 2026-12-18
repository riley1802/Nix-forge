# Cassini knowledge models

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/cassini-knowledge.nix` · **Last checked:** 2026-12-17

Two small llama.cpp servers on the CPU: **Harrier** for embedding text (meaning search for Cassini) and **Qwen3-Reranker-0.6B** for re-ranking search hits. They listen on loopback only; Tailscale Serve gives HTTPS on the same ports for the tailnet. There is no API key: the tailnet is the lock, like [SearXNG](searxng.md) and [Nemotron Speech](nemotron-speech.md).

These are **not** the retired GPU llama.cpp chat servers (ports 8081–8082, 8084–8085, 8087–8088). They are **not** [Spark](spark.md). Spark stays off. Riley asked for these two CPU servers on Dec 17, 2026, as Cassini job 5 step 1.

## At a glance
| | Harrier | Qwen3 reranker |
|---|---|---|
| Tailnet address | https://nixos.taile9f484.ts.net:8086 | https://nixos.taile9f484.ts.net:8110 |
| Local port | `127.0.0.1:8086` | `127.0.0.1:8110` |
| Unit | `cassini-harrier.service` | `cassini-reranker.service` |
| Config | `modules/services/cassini-knowledge.nix`, `packages/llama-cpp-cpu.nix` | same |
| Data | `/var/lib/cassini-knowledge/cache` (llama.cpp cache); weights in the Nix store | same |
| Secrets | none | none |

## How it's set up
Sources: `modules/services/cassini-knowledge.nix`, `packages/llama-cpp-cpu.nix`, `modules/network/tailscale.nix`, `modules/services/homepage.nix`, `hosts/nixos/default.nix`.

- **CPU only.** Both units set `CUDA_VISIBLE_DEVICES=""` and pass **`-ngl 0`**. llama-server's default is auto, which would use a GPU on this desktop. The package builds the tools server and skips v0.8.0's unified `llama` binary, which does not compile (its include path is empty).
- **Harrier:** `microsoft/harrier-oss-v1-0.6b` as Q8_0 GGUF (`harrier-oss-v1-0.6B-Q8_0.gguf`, 639,447,872 bytes, MIT). Store hash `sha256-+XCSvXP2gUuLEXDKhVBxvEaLX6LPYabefh0sSopqULA=` (file sha256 hex `f97092bd73f6814b8b1170ca855071bc468b5fa2cf61a6de7e1d2c4a8a6a50b0`). 1024-dimensional embeddings, last-token pooling, L2 norm; the model allows 32768 context but the server slot is **8192** (`-c 8192`). Alias `harrier-oss-v1-0.6b`.
- **Reranker:** official `ggml-org/Qwen3-Reranker-0.6B` Q8_0 (`qwen3-reranker-0.6b-q8_0.gguf`, 639,153,184 bytes, Apache-2.0). Store hash `sha256-IsmXnOT7zcWs3DEMZkHDJ5fv8aqYC496Lbio6iNCmkg=` (file sha256 hex `22c9979ce4fbcdc5acdc310c6641c32797eff1aa980b8f7a2db8a8ea23429a48`). Alias `qwen3-reranker-0.6b`.
- **Build:** `llama-cpp-cpu` is ggml-org llama.cpp **v0.8.0** (commit `8642541b255bfb5dc39cd351a178be09013a55d6`), with no CUDA. Spark's GPU packages are unchanged.
- **Process:** user `cassini-knowledge`, home `/var/lib/cassini-knowledge`, 8 threads, `-np 1`, `LLAMA_CACHE` under `/var/lib/cassini-knowledge/cache`. Memory caps: 6 GiB (Harrier), 4 GiB (reranker).
- **Tailscale Serve** on 8086 and 8110 when the module is on. **Homepage** cards in the AI group (Harrier: magnify; reranker: text-search), status from `/health`.

### Harrier: query vs document text
Do **not** pass `--jinja` to the server. Queries need an instruction prefix; documents are raw text.

Instruction line for a **query** (one line, then your query text):

`Instruct: Given a web search query, retrieve relevant passages that answer the query\nQuery: <text>`

**Documents** are passed as plain text with no instruction prefix.

## Use it
1. Task: see if each server is up.
```sh
curl -s http://127.0.0.1:8086/health
curl -s http://127.0.0.1:8110/health
```

2. Task: embed a **document** (raw text).
```sh
curl -s http://127.0.0.1:8086/v1/embeddings \
  -H 'Content-Type: application/json' \
  -d '{"input": "NixOS is a Linux distribution built on Nix.", "model": "harrier-oss-v1-0.6b"}'
```

3. Task: embed a **query** (instruction prefix required).
```sh
curl -s http://127.0.0.1:8086/v1/embeddings \
  -H 'Content-Type: application/json' \
  -d '{"input": "Instruct: Given a web search query, retrieve relevant passages that answer the query\nQuery: What is NixOS?", "model": "harrier-oss-v1-0.6b"}'
```

4. Task: re-rank documents for a query. The server accepts the **Jina** shape (`query` + `documents`) and also **`texts`** (TEI-style).
```sh
curl -s http://127.0.0.1:8110/v1/rerank \
  -H 'Content-Type: application/json' \
  -d '{
    "model": "qwen3-reranker-0.6b",
    "query": "What is the capital of France?",
    "documents": [
      "Paris is the capital and largest city of France.",
      "Berlin is the capital of Germany."
    ]
  }'
```
Check: the Paris passage scores higher than the Berlin one.

## Start, stop, restart
These ask for your password (`pkexec`).
```sh
pkexec systemctl restart cassini-harrier.service
pkexec systemctl restart cassini-reranker.service
```
```sh
pkexec systemctl stop cassini-harrier.service cassini-reranker.service
```
```sh
pkexec systemctl start cassini-harrier.service cassini-reranker.service
```
Check:
```sh
systemctl is-active cassini-harrier.service cassini-reranker.service
```

## Health and logs
```sh
systemctl status cassini-harrier.service cassini-reranker.service --no-pager
```
```sh
journalctl -u cassini-harrier.service -b -n 50 --no-pager
journalctl -u cassini-reranker.service -b -n 50 --no-pager
```
```sh
ss -ltn 'sport = :8086 or sport = :8110'
```
- Each should listen on `127.0.0.1` only.

## Turn it on or off for good
The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md).

Line in `hosts/nixos/default.nix`:
```
my.services.cassini-knowledge.enable = true; # Cassini knowledge models, Harrier embeddings and Qwen3 re-ranker, CPU only, tailnet HTTPS on 8086 and 8110
```
1. Set `false` (or `true`), or use `nixctl disable services/cassini-knowledge` / `nixctl enable services/cassini-knowledge`.
2. Commit, push, and wait for Comin (see [GitOps and deploys](gitops-and-deploys.md)).
3. Check: `systemctl is-active cassini-harrier.service cassini-reranker.service`.

## Checked on this desktop
Dec 17 2026, from the built package, before this is deployed. Both servers were started by hand with the same flags as the units, then stopped. They are not running as systemd units until this is merged and the desktop switches.

- `GET /health` on 8086 and 8110 both returned `{"status":"ok"}`.
- A document embedding was 1024 numbers with length 1. A query about NixOS scored 0.74 against a NixOS sentence and 0.32 against an unrelated sentence.
- Re-ranking "What is the capital of France?" scored the Paris sentence 0.994 and the Berlin sentence 0.0008.
- Speed, model already loaded, one request at a time, 8 threads: 8 short sentences in 213 ms (about 38 a second). Four passages of about 3,300 characters took 4.5 s (about 0.9 a second). A mail-sized chunk will be closer to the slow number.
- The log says no GPU was found, which is what the CPU-only build is supposed to do. On start it also warns that the batch is larger than the micro-batch and sets both to 512. That is the setting it actually ran with.

## Related
- [SearXNG](searxng.md) — search before you embed or re-rank.
- [Crawl4AI](crawl4ai.md) — read pages after search.
- [Cassini hub](jarvis-hub.md) — the app; knowledge plumbing is still being wired.
- [Tailscale](tailscale.md) — Serve routes for 8086 and 8110.
- [Homepage](homepage.md) — AI group cards.