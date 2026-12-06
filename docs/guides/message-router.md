# Message router

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/message-router/message-router.nix` · **Last checked:** 2026-12-06

A small classifier on the CPU that reads each message you send the voice assistant and answers `phone` (the small model on your phone answers) or `flint` (wake Flint on Minty). The [Cassini hub](jarvis-hub.md) asks it in Auto mode, and it retrains itself every night.

## At a glance
| | |
|---|---|
| Address | none (loopback only, not on the tailnet) |
| Local port | `127.0.0.1:8091` |
| Unit | `message-router.service`; training `message-router-train.service` + `message-router-train.timer`; `message-router-train-on-deploy.service`; one-off `message-router-compare.service` |
| Config | `modules/services/message-router/message-router.nix`, `modules/services/message-router/examples.toml` (the examples it learns from), `modules/services/message-router/router.py` |
| Data | `/var/lib/message-router/` (`current` link to the running model, `models/<id>/metrics.json`, `last-train.json`, `corrections.jsonl`, `compare/2026-12-01/summary.json`, `hf/` weight cache) |
| Secrets | none |

## How it's set up
Sources: `modules/services/message-router/message-router.nix`, `router.py`, `examples.toml`, `.github/workflows/router-report.yml`, README section "Message router".

- It is a SetFit classifier (your pick over d1-2B, Dec 1 2026): a sentence-embedding model fine-tuned on example messages, plus a logistic-regression head. CPU only; `CUDA_VISIBLE_DEVICES` is empty, so neither GPU is touched.
- Base model: `my.services.message-router.baseModel`, default `sentence-transformers/paraphrase-mpnet-base-v2`.
- `message-router.service` runs `router.py serve` as user `message-router` on `127.0.0.1:8091` with 2 threads, 2 GB memory cap, loopback-only network. It works offline (`HF_HUB_OFFLINE=1`). It does not log the messages it gets.
- Endpoints: `POST /route` `{"text": "..."}` answers `{"route": "phone"|"flint", "confidence", "ms", "model"}`. `POST /feedback` `{"text": "...", "route": "phone"|"flint"}` stores a correction. `GET /health` shows the running model and its held-out score (503 until a model exists).
- Training (`message-router-train.service`) runs nightly at 04:30 (`Persistent = true`, so a missed night runs at next boot) and after any deploy that changes `examples.toml`, `router.py` or `baseModel`. It runs at idle CPU priority, up to 3 hours, 8 GB memory cap. If nothing is new it does nothing. Otherwise it trains a new model, scores old and new on `[test]`, and swaps the new one in only if it scores at least as well. The service picks up the swap by itself.
- Training downloads weights from Hugging Face the first time and caches them in `/var/lib/message-router/hf`.
- `message-router-compare.service` trained three base models once (run `2026-12-01`) so you could pick `baseModel`; it does not run again once `compare/2026-12-01/summary.json` exists. It swaps nothing.
- `/var/lib/message-router` is readable without sudo (mode 0755) so the GitHub runner can print reports.

## Hook it up
- The [Cassini hub](jarvis-hub.md) calls `http://127.0.0.1:8091/route` for every message in an Auto chat, with a 3 second timeout. Nothing else to connect.
- It only accepts connections from this computer. Another device cannot reach it, by design.
- The future thumbs-up/down in the app is meant to call `/feedback`.

## Use it
1. Task: ask it where a message would go. Why: to see what it decides without the app. Check: the answer has `"route"`.
```sh
curl -s http://127.0.0.1:8091/route -d '{"text": "what time is it in tokyo"}'
```
2. Task: correct a wrong answer. Why: corrections are trained on at the next retrain (never used for scoring). Check: the answer is `{"ok": true, "trains": "next nightly retrain"}`.
```sh
curl -s http://127.0.0.1:8091/feedback -d '{"text": "write me a rust function that parses the deploy log", "route": "flint"}'
```
3. Task: teach it with examples. Why: `examples.toml` is the one file to edit. Add a line under `[train]` to teach, under `[test]` to check; keep test lines different from train lines. Push on `staging` (see "Turn it on or off for good" for the steps). Check: after the deploy a retrain is queued; read the result:
```sh
cat /var/lib/message-router/last-train.json
```
4. Task: see how good the running model is. Check: `accuracy` and `test_size`.
```sh
cat /var/lib/message-router/current/metrics.json
```
5. Task: full report. Why: one page with training state, scores, the base-model comparison and a live check. How: on github.com, repo Nix-forge, Actions tab, workflow `router-report`, button "Run workflow". Check: the run's log shows the sections.

## Start, stop, restart
These ask for your password.
```sh
sudo systemctl restart message-router.service
```
```sh
sudo systemctl stop message-router.service
```
```sh
sudo systemctl start message-router.service
```
Retrain now instead of waiting for 04:30 (skips if nothing is new):
```sh
sudo systemctl start message-router-train.service
```
Check:
```sh
systemctl is-active message-router.service
```

## Health and logs
```sh
curl -s http://127.0.0.1:8091/health
```
`"ok": true` and a `"model"` name mean it is serving.
```sh
systemctl status message-router.service --no-pager
```
```sh
journalctl -u message-router.service -n 50 --no-pager
```
```sh
journalctl -u message-router-train.service -n 80 --no-pager
```
```sh
systemctl list-timers message-router-train.timer --no-pager
```
```sh
ls -la /var/lib/message-router /var/lib/message-router/models
```
```sh
cat /var/lib/message-router/compare/2026-12-01/summary.json
```
```sh
wc -l /var/lib/message-router/corrections.jsonl
```
(No `corrections.jsonl` yet means no corrections were sent.)

## Turn it on or off for good
The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md).

The line is in `hosts/nixos/default.nix`: `my.services.message-router.enable = true;`.

`nixctl enable/disable` do not work for this module: for a module in its own folder nixctl builds the wrong option name (`my.services.message-router.message-router`), and `nixctl map` shows it as `off` even while it runs. Edit by hand:

1. Task: go to the repo clone on `staging`. Check: `git status` says "On branch staging".
```sh
cd /etc/nixos && git switch staging && git pull
```
2. Task: change `true` to `false` (or back). In nano: Ctrl+O, Enter to save, Ctrl+X to quit. Check: `git diff` shows that one line.
```sh
nano hosts/nixos/default.nix
```
3. Task: commit and push. Why: `check.yml` builds it on the runner `nixos`, then `promote` moves `main`. Check: the Actions tab on github.com shows it green.
```sh
git commit -am "message-router: off" && git push
```
4. Task: wait about a minute for Comin. Check:
```sh
systemctl is-active message-router.service
```
With the router off, Auto chats in the hub fail with "The router didn't answer"; Fast, Smart and Flint still work.

## Change its settings
- Base model: `my.services.message-router.baseModel = "BAAI/bge-small-en-v1.5";` in `hosts/nixos/default.nix`. The three compared models are listed in `compareModels` in the module; their scores are in `compare/2026-12-01/summary.json`. A change queues a retrain after the deploy.
- Nightly time: `OnCalendar = "*-*-* 04:30:00"` in the module.
- Port 8091, threads and memory caps are fixed in the module's `let` block and `serviceConfig`.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| `/health` gives 503, `/route` says "no model trained yet" | No training finished yet | `journalctl -u message-router-train.service -n 80 --no-pager` | `sudo systemctl start message-router-train.service` and wait; it needs internet the first time for the weights |
| Training failed | Out of memory (8 GB cap), no network, or a bad line in `examples.toml` | same journal command | Fix the cause, then start the train unit again |
| New examples didn't change anything | The new model scored worse on `[test]`, so it was not swapped in | `cat /var/lib/message-router/last-train.json` | Add more or clearer `[train]` lines |
| `/route` gives 400 | Body is not `{"text": "..."}` or longer than the limit | the error text | Send valid JSON |
| Hub says the router didn't answer | Service down or slower than 3 s | `systemctl is-active message-router.service` | `sudo systemctl restart message-router.service` |

## Remove it
1. Turn it off (above).
2. What stays: everything in `/var/lib/message-router` (models, corrections, weight cache). Turning it back on uses the same models at once.
3. To delete the data for good:
```sh
sudo rm -rf /var/lib/message-router
```
4. To get it back after deleting: turn it on; the next training run downloads the weights and trains a new model from `examples.toml`. Corrections in `corrections.jsonl` are gone with the folder.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
