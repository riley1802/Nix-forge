# Muse Glimmer 1.5 30B (IQ2_XS)

**Device:** Minty (`rileys-minty`, user `riley`) · **Installed by hand** (not Nix) · **Last checked:** 2026-12-24

A 30B thinking model that runs on llama.cpp by hand. It is **not** in [PolyStrata](polystrata.md): nothing starts it for you, and your coding apps don't see it. It writes about 8 tokens (word pieces) a second, so it's for questions you can wait on, not quick chat.

## At a glance
| | |
|---|---|
| Model | `~/muse-bench/models/Muse-Glimmer-1.5-30B-GSQ-RCO-IQ2_XS.gguf` (11 GB) |
| Engine | `~/muse-bench/engine/llama/` (llama.cpp b13656, Unsloth build) |
| Port | 127.0.0.1:8097, only while you run the server |
| Test answers and timings | `~/muse-bench/results/` |
| Thinking level | use `medium`; the model's own default is `xhigh`, which is much slower |

## Before you start
It needs almost the whole GPU. Close games, and free Qwen4 if it's loaded:

```sh
curl -s -X POST http://127.0.0.1:8090/unload -H "Authorization: Bearer $(cat ~/.config/polystrata/api-key)" -H 'Content-Type: application/json' -d '{}'
```

`{"status": "not loaded"}` also means the GPU is free. While Muse Glimmer runs, don't use Qwen4, Qwen3.6 or Flint: they won't both fit.

## Chat in the terminal
```sh
~/muse-bench/engine/llama/llama-cli -m ~/muse-bench/models/Muse-Glimmer-1.5-30B-GSQ-RCO-IQ2_XS.gguf -c 32768 -ctk q8_0 -ctv q8_0 --fit off -ngl 99 --n-cpu-ffn 25 -t 8 --reasoning-effort medium
```
Wait for the `>` prompt, type, press Enter. It prints its thinking first, then the answer after `[End thinking]`. Type `/exit` to quit, which also frees the GPU.

## Use it from another program
This starts an OpenAI-style API at `http://127.0.0.1:8097/v1` (no key, this computer only, no web page). Ctrl+C stops it.

```sh
~/muse-bench/engine/llama/llama-server -m ~/muse-bench/models/Muse-Glimmer-1.5-30B-GSQ-RCO-IQ2_XS.gguf --host 127.0.0.1 --port 8097 -np 1 --jinja -c 32768 -ctk q8_0 -ctv q8_0 --fit off -ngl 99 --n-cpu-ffn 25 -t 8 --reasoning-effort medium
```
In a second terminal:
```sh
curl -s http://127.0.0.1:8097/health
```

## How much text to give it
| Size | What to expect |
|---|---|
| 4K tokens | first word in 8 s |
| 8K | first word in 17 s |
| **16K** | first word in 33 s; the most that still feels usable for a sub-agent |
| 31K | first word in 64 s |
| 256K, overnight | starts, tested with 21K in it. A full one takes at least 10 min to read (estimate) |
| 1M | starts, tested with 9K in it. At least 83 min to read (estimate) |

For the big sizes, change these parts of either command:
- **256K:** `-c 262144` and `--n-cpu-ffn 39`
- **1M:** `-c 1048576` and `--n-cpu-ffn 36`, and add `-nkvo -ub 128`

## Settings that matter
- `--n-cpu-ffn 25`: how many of the 52 layers keep part of their work in normal RAM. Higher uses less GPU memory and is slower.
- `--reasoning-effort`: `low`, `medium`, `high` or `xhigh`. One small coding question took 30 s on low, 142 s on medium and 376 s on xhigh.
- Leave out the "draft" helper model from the model page: it made writing 2 to 4 times slower on this 8 GB card.

## When it breaks
- **`CUDA error: out of memory`, or it quits while loading:** something else is using the GPU. Check with `nvidia-smi`, close it, or raise `--n-cpu-ffn` by 3.
- **Very slow (under 1 token a second):** make sure `-t 8` is there. 16 threads dropped it to 0.6.

## Remove it (frees about 14 GB)
Delete `~/muse-bench`. That also deletes the saved test answers. Nothing else uses it.

## Tested
On Minty, Dec 24, 2026: both 32K commands above, as written; every size in the table; the unload command. Scores on medium: tool call 4/4, bug fix 13/13 (tests run), exact instructions 5/5, one maths question right. That is only four prompts.
**Not tested:** NixOS config changes, plain writing, pictures, a completely full 256K or 1M context, the 256K and 1M settings in the terminal chat (they ran in the server). The Strata engine loaded this model but never finished an answer in about a minute, cause unknown.
