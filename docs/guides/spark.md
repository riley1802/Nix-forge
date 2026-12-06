# Spark (Spark-X2.6-4B llama.cpp server)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/spark.nix` · **Last checked:** 2026-12-06

**Status: OFF since Dec 1 2026** (your call: it filled the GTX 1660 SUPER). Nothing was deleted. Spark is a local chat model, Spark-X2.6-4B, served by llama.cpp with a DSpark drafter for faster answers; the [Pi coding agent](pi-agent.md) used it and is off with it.

## At a glance
| | |
|---|---|
| Address | `https://nixos.taile9f484.ts.net:8083` (tailnet only, once on) |
| Local port | `127.0.0.1:8083` (once on) |
| Unit | `llama-cpp-spark.service` (does not exist while off) |
| Config | `modules/services/spark.nix`, `packages/llama-cpp.nix`, `modules/apps/pi.nix` (Pi), `hosts/nixos/default.nix` |
| Data | `/var/lib/llama-cpp/models` (`Spark-X2.6-4B-Q4_K_M.gguf`, `Spark-X2.6-4B-DSpark.gguf`), `/var/lib/llama-cpp/cache`; source copies in `~/llama-models` |
| Secrets | `secrets/llama-api-key.age` -> `/run/agenix/llama-api-key` (mode 0440, group `users`) |

## How it's set up
Sources: `modules/services/spark.nix`, `modules/apps/pi.nix`, `modules/network/tailscale.nix`, `modules/services/jarvis-voice/jarvis-voice.nix`, `hosts/nixos/default.nix`, README sections "Spark" and "Pi".

- `hosts/nixos/default.nix`: `my.services.spark.enable = false;` ("Off by Riley, Dec 1: it filled the 1660 Super. Nothing deleted.") and `my.apps.pi.enable = false;` ("Off with Spark: Pi only talks to the Spark server.").
- Once on: `llama-server` from `packages/llama-cpp.nix` (the XHToken fork, needed for `draft-dspark`) as user `llama`, on `127.0.0.1:8083`, model alias `spark`, context 32768, one slot, `--fit on` (may move layers to the CPU instead of shrinking context), q8_0 KV cache for target and draft, flash attention on, temperature 1.0, top-p 0.95, reasoning on, drafter with up to 7 draft tokens.
- GPU: the GTX 1660 SUPER only (`CUDA_VISIBLE_DEVICES` set to its UUID). It waits up to 30 s for the NVIDIA device files before starting.
- API key: the server reads `/run/agenix/llama-api-key` through a systemd credential, so the key is not in the Nix store or the process list. `/health` stays open without a key. The desktop user can read the key file (for Pi).
- Model files: on each deploy an activation script copies the two GGUF files from `~/llama-models` to `/var/lib/llama-cpp/models` if they differ. The unit only starts if both files exist there.
- Network: Tailscale Serve publishes HTTPS on tailnet port 8083, and the firewall opens 8083 on `tailscale0` only. The module's first line calls it a "Web page on port 8083".
- It cannot run together with [Jarvis's voice](jarvis-voice.md): both need the 1660 SUPER, and the build refuses both on.

## Hook it up
Only once it is on.
- Pi: `my.apps.pi.enable = true` points Pi at `http://127.0.0.1:8083` with model `spark`; Pi needs Spark on (the build refuses Pi without it).
- Other programs (on the desktop or on the tailnet) use `http://127.0.0.1:8083` or `https://nixos.taile9f484.ts.net:8083` with the key from `/run/agenix/llama-api-key` as a Bearer token. llama-server's endpoint list is upstream's and not spelled out in this repo.
- In a browser on a tailnet device: `https://nixos.taile9f484.ts.net:8083` (the web page; what it looks like is not confirmed from the config).

## Use it
Only once it is on.
1. Task: check it is up. Check: an `ok` status.
```sh
curl -s http://127.0.0.1:8083/health
```
2. Task: ask it something with the key (read from the file, not shown). Check: a JSON answer with text. The `/v1/chat/completions` path is llama-server's standard one, not from this repo.
```sh
curl -s http://127.0.0.1:8083/v1/chat/completions -H "Authorization: Bearer $(cat /run/agenix/llama-api-key)" -H 'Content-Type: application/json' -d '{"model": "spark", "messages": [{"role": "user", "content": "Say hi in five words."}]}'
```

## Start, stop, restart
Only once it is on. These ask for your password.
```sh
sudo systemctl restart llama-cpp-spark.service
```
```sh
sudo systemctl stop llama-cpp-spark.service
```
```sh
sudo systemctl start llama-cpp-spark.service
```

## Health and logs
GPU background: [NVIDIA and GPUs](nvidia-and-gpus.md).

Confirm it is off:
```sh
systemctl is-active llama-cpp-spark.service
```
```sh
grep -n "spark.enable\|pi.enable\|jarvis-voice.enable" /etc/nixos/hosts/nixos/default.nix
```
The kept model files:
```sh
ls -l ~/llama-models /var/lib/llama-cpp/models
```
Once on:
```sh
systemctl status llama-cpp-spark.service --no-pager
```
```sh
journalctl -u llama-cpp-spark.service -n 50 --no-pager
```
```sh
nvidia-smi
```

## Turn it on or off for good
The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md).

To turn it on you must turn Jarvis's voice off (same GPU). Pi is optional.

1. Task: go to the repo clone on `staging`. Check: `git status` says "On branch staging".
```sh
cd /etc/nixos && git switch staging && git pull
```
2. Task: edit `hosts/nixos/default.nix`: set `my.services.spark.enable = true;`, `my.services.jarvis-voice.enable = false;`, and if you want Pi, `my.apps.pi.enable = true;`. Why: the build refuses Spark and Jarvis's voice together, and Pi without Spark. `nixctl enable services/spark` and `nixctl enable apps/pi` can flip those two lines, but not Jarvis's voice (its module is in its own folder, so nixctl builds the wrong option name); change that one by hand. Check: `git diff` shows the lines.
```sh
nano hosts/nixos/default.nix
```
3. Task: commit and push; `check.yml` builds, `promote` moves `main`. Check: green run in the Actions tab.
```sh
git commit -am "spark: on, jarvis-voice: off" && git push
```
4. Task: wait about a minute for Comin. Check:
```sh
systemctl is-active llama-cpp-spark.service
```
If it stays inactive, the model files are missing from `/var/lib/llama-cpp/models` (see Troubleshooting).

To turn it off again, reverse the lines (Pi off first, or in the same commit).

## Change its settings
All server flags are in the `ExecStart` list in `modules/services/spark.nix` (context, sampling, draft settings, port). Model file names are `modelFile` and `draftFile` in the `let` block. The module notes: do not set `-ngl 999` on this 6 GB card.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Build error: "jarvis-voice and spark both need the GTX 1660 SUPER" | Both on | `grep -n "spark.enable\|jarvis-voice.enable" /etc/nixos/hosts/nixos/default.nix` | Turn Jarvis's voice off |
| Build error: "apps/pi needs services/spark" | Pi on without Spark | same grep with `pi.enable` | Turn Spark on or Pi off |
| Unit inactive, never starts | A model file is missing (start condition) | `ls -l ~/llama-models /var/lib/llama-cpp/models` | Put both GGUF files in `~/llama-models` and deploy again |
| "NVIDIA device nodes are not present" | Driver not loaded yet at boot | journal | It retries by itself; check `nvidia-smi` |
| Out of memory on the GPU | Card full | `nvidia-smi` | Make sure nothing else uses the 1660 SUPER |
| 401 from the API | Missing or wrong key | none (do not print the key) | Send `Authorization: Bearer` with `/run/agenix/llama-api-key` |

## Remove it
It is already off. What stays: the model files in `~/llama-models` and `/var/lib/llama-cpp`, and `secrets/llama-api-key.age`. To free the disk space:
```sh
sudo rm -rf /var/lib/llama-cpp
```
To get it back after that, keep `~/llama-models`: the next deploy with Spark on copies the files back.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
