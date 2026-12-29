# Qwen4 on the desktop

**Device:** NixOS desktop (`nixos`) · **Modules:** `modules/agents/qwen4-3050.nix`, `modules/agents/qwen4-1660.nix`, shared part `modules/agents/qwen4.nix` · **Last checked:** 2026-12-29

Two copies of Qwen4 35B-A3B (the 2-bit version) on this desktop, one per NVIDIA card. Each is its own PolyStrata server with its own page, port and on/off switch. You picked the sizes on Dec 29, 2026: 256K of context on the RTX 3050, 128K on the GTX 1660 SUPER. Minty's PolyStrata is separate: [PolyStrata](polystrata.md).

## At a glance
| | RTX 3050 | GTX 1660 SUPER |
|---|---|---|
| Page and API | https://nixos.taile9f484.ts.net:8090 | https://nixos.taile9f484.ts.net:8091 |
| Local port | 127.0.0.1:8090 | 127.0.0.1:8091 |
| Switch | `my.agents.qwen4-3050.enable` | `my.agents.qwen4-1660.enable` |
| Unit | `qwen4-3050.service` | `qwen4-1660.service` |
| Context | 262,144 tokens | 131,072 tokens |
| Unloads after | 30 minutes without a request | 2 minutes without a request |
| Logs | `/var/log/qwen4/3050.log`, `3050-engine.log` | `/var/log/qwen4/1660.log`, `1660-engine.log` |

| | |
|---|---|
| Model name | `qwen4-35b-a3b-ista-iq2s` |
| Reach | tailnet only; the API needs the key |
| Key | `secrets/cassini-hub-polystrata.age`, the same key Minty's PolyStrata takes |
| Model files | `/var/lib/qwen4/models` (35 GB), fetched by `qwen4-files.service` |

## How it's set up
- **Engine:** PolyStrata v0.2.20-poly.17, the project's own CUDA 13 build, with its server and NVIDIA's CUDA libraries. All pinned by checksum in `packages/polystrata.nix`.
- **Model:** ISTA-DASLab's GSQ-RCO **IQ2_S** (13.4 GB) with the **Q8_0** n-gram table (21.8 GB), pinned to one Hugging Face commit and checked by sha256.
- **Shared memory:** both servers read the same model file (`STRATA_POLY_MIRROR=0`), so two copies don't need the RAM twice.
- **Big context on small cards:** 32,768 tokens of context stay on the card and the rest sits in RAM (`--kv-resident 32768`). With all of it on the card, the 3050 ran out of memory at 160K.
- **1660 SUPER:** `--prompt-int8` makes it read prompts about 2.6 times faster. PolyStrata doesn't officially support this card, so test it after every engine bump.
- **Loads on demand:** the page is always up, but the model loads on the first request and leaves the card when nobody has used it for a while: 30 minutes on the 3050 (your pick, Dec 29, 2026, for the voice assistant), 2 minutes on the 1660, like Minty's Qwen4. Each card's module has its own `idleUnload`, in seconds. Until it unloads, the 3050's copy keeps most of that card's memory, so a game or heavy app may not fit beside it; `pkexec systemctl restart qwen4-3050` frees it at once.
- **When a card is busy:** a server loads only if about 4.5 GB of its card is free. Otherwise it answers 503 and tries again on the next request.
- **Locked down:** its own user (`qwen4`), only the NVIDIA devices, no network beyond this computer, at most 17 GB of RAM each, and last in line for the processor.
- **Logs are files, not the journal,** because the journal can be read on the tailnet with no sign-in ([journal gateway](journal-gateway-desktop.md)).

## Hook it up
1. **The files.** Ten seconds after the first deploy, `qwen4-files` copies the model files from the benchmark folder (`my.agents.qwen4.seedDir`), or downloads them, then starts both servers. The copy takes several minutes; a download takes as long as 35 GB takes.
   ```sh
   systemctl status qwen4-files.service --no-pager
   ```
2. **Check both servers.**
   ```sh
   curl -s http://127.0.0.1:8090/health; echo; curl -s http://127.0.0.1:8091/health
   ```
3. **Open a page** and paste the PolyStrata key when it asks. It's the key you use for Minty's page.
4. **An app:** base URL `https://nixos.taile9f484.ts.net:8090/v1` (or `:8091/v1`), the key, and the model name above.
5. **Once the files are in place,** the `seedDir` line in `hosts/nixos/default.nix` can go, and then the benchmark folder.

## Turn one off
In `hosts/nixos/default.nix`, set that card's `enable` to `false` in a pull request, or for now:
```sh
pkexec systemctl stop qwen4-1660.service
```
Stopping lasts until the next boot or deploy.

## Health and logs
```sh
systemctl status qwen4-3050.service qwen4-1660.service --no-pager
```
```sh
pkexec tail -n 40 /var/log/qwen4/3050.log
```

## Troubleshooting
| What you see | Likely cause | Fix |
|---|---|---|
| The unit is inactive, "condition check" | The model files aren't there yet | `systemctl status qwen4-files.service` |
| 401 | Wrong or missing key | Use the key from Minty's PolyStrata |
| 503 about free VRAM | Something else is using the card | Close it, or use the other card |
| "card 0 is ..., not ..." in the journal | A card moved to another slot | Fix `gpu` in that card's module |
| Slow first answer | The model is loading | Normal after 30 minutes (3050) or 2 minutes (1660) without a request |

## Measured
On Dec 28-29, 2026, in the benchmark folder, with the Rust server off, one run per size. Each run filled the context and had to find one hidden code; that shows it can read that far, not that it understands all of it.

| Both cards at once | Reading it full | Writing when full | Least RAM free |
|---|---|---|---|
| 3050 at 256K | 5.5 min | 49 tokens/s | 10.6 GB (1660 also at 256K) |
| 1660 at 128K | 8.6 min | 60 tokens/s | 13.9 GB (3050 also at 128K) |

- **Both at 512K:** ran, but left 2.6 GB of RAM and wrote at 14 to 21 tokens/s. Don't.
- **2-bit against 3-bit:** 166 and 169 right out of 200 exam questions; about even on 24 judgement prompts.
- **Obscure facts:** 4 right out of 60. Give it web search for facts.

## Tested
On Dec 29, 2026, before the first deploy: this module's own scripts, run under your user in a similar sandbox, with the Rust server off.
- **Files:** copied, checksums right, tokenizer made from the model file.
- **Key:** requests without it get 401. The pages load.
- **Both full at once:** the 3050 read 248,577 tokens in 5.4 min and the 1660 read 123,421 in 8.6 min. Both found the hidden code and wrote at about 53 tokens/s. At least 13 GB of RAM stayed free.
- **Unload:** with both cards set to 2 minutes at the time, both were empty after 150 seconds without a request (the 3050 keeps the 800 MiB your screen uses). The next answer started in 7 to 8 seconds; the very first load took 14.
- **Speed:** short answers started at about 45 tokens/s and reached 63 as the engine learned which parts to keep on the card.

**Not tested:** the real system units (their user, device limits and the encrypted key), the tailnet addresses, the Homepage cards, the download from Hugging Face, the 503 when a card is busy, and running beside the Rust server.

## Remove it
Set both `enable` lines to `false` and deploy. Then, if you want the space back, delete `/var/lib/qwen4` and `/var/log/qwen4` (the model files can be downloaded again).
