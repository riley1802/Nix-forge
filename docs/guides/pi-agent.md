# Pi coding agent

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/apps/pi.nix` · **Last checked:** 2026-12-06

**Status: OFF.** `my.apps.pi.enable = false;` in `hosts/nixos/default.nix`, because Pi only talks to the Spark model server, and Spark was turned off on Dec 1 (it filled the GTX 1660 SUPER). Nothing was deleted.

Pi is a terminal coding agent (the `pi` command). It uses the local Spark-X2.6-4B model on `http://127.0.0.1:8083`, and its config is the `pi/` folder of this repo, so it behaves the same from any working folder.

## At a glance
| | |
|---|---|
| Address | none (terminal program; it calls `http://127.0.0.1:8083/v1`) |
| Local port | none of its own (Spark is 127.0.0.1:8083) |
| Unit | none (Spark's unit is `llama-cpp-spark.service`) |
| Config | `/etc/nixos/pi` (`models.json`, `settings.json`, `APPEND_SYSTEM.md`, `skills/`, `extensions/`) |
| Data | `~/.local/state/pi/sessions` (transcripts), `~/.local/state/pi/memory` (pi-memory notes) |
| Secrets | `/run/agenix/llama-api-key` (from `secrets/llama-api-key.age`), read by `pi-spark-key` |

## How it's set up

Sources: `modules/apps/pi.nix`, `pi/models.json`, `pi/settings.json`, `modules/services/spark.nix`, `modules/core/overlays.nix`, `hosts/nixos/default.nix`, README "Pi" and "Repository layout".

- `pi-coding-agent` 1.4.0 from the unstable pin (26.05 has 0.75.4).
- The `pi` on PATH is a wrapper that sets three variables, then runs the real program:
  - `PI_CODING_AGENT_DIR=/etc/nixos/pi` (the repo's `pi/` folder)
  - `PI_CODING_AGENT_SESSION_DIR=~/.local/state/pi/sessions`
  - `PI_MEMORY_DIR=~/.local/state/pi/memory`
  The same three are also set for every login session.
- `pi-spark-key` prints the API key from `/run/agenix/llama-api-key` (mode `0440`, group `users`). `models.json` reads the key by running `/run/current-system/sw/bin/pi-spark-key`, so the key is never written in the config.
- `models.json`: one provider `spark`, base URL `http://127.0.0.1:8083/v1`, OpenAI-completions API, model `spark` (Spark-X2.6-4B), 32768 context, 8192 max output.
- `settings.json`: default provider and model `spark`; the built-in llama.cpp extension is turned off (`-builtin:llama.cpp`), so Pi never starts its own model server; packages `@juicesharp/rpiv-ask-user-question` and `pi-memory`; thinking level `minimal` for spark.
- Skills: `pi/skills/nixos-managing` (Part 1 only; force it with `/skill:nixos-managing`). `pi/extensions/` is empty now.
- Gitignored files Pi writes beside the config: `auth.json`, `trust.json`, `models-store.json`.
- The module refuses to build if Spark is off: "apps/pi needs services/spark (nixctl enable services/spark)".

## Hook it up

Pi only works with Spark on. Spark (`modules/services/spark.nix`, unit `llama-cpp-spark.service`) runs `llama-server` on `127.0.0.1:8083` and uses the GTX 1660 SUPER, which Jarvis's voice also uses now. Turning Spark back on is a GPU-memory decision, not just a switch.

## Use it

Only after it is turned on (see below):

1. Check Spark answers.
   Why: Pi has no other model.
   ```sh
   curl -fsS http://127.0.0.1:8083/health
   ```
   Check: a JSON reply (Spark's `/health` stays open without the key, per `spark.nix`).
2. Start Pi in the folder you want to work on.
   ```sh
   cd ~/some-project
   pi
   ```
   Check: Pi opens and shows model `spark`.
3. Load the NixOS skill when working on this repo: type `/skill:nixos-managing` in Pi.

## Start, stop, restart

Pi has no service; it runs while you have it open. Quit it from inside Pi. Spark is the service behind it:
```sh
sudo systemctl restart llama-cpp-spark
```
(asks for your password; only exists while Spark is on).

## Health and logs

While off, these confirm the state:
```sh
grep -n -E 'apps\.pi\.enable|services\.spark\.enable' /etc/nixos/hosts/nixos/default.nix
```
```sh
ls /etc/nixos/pi
```
```sh
command -v pi
```
`command -v pi` prints nothing while Pi is off. Once on:
```sh
systemctl status llama-cpp-spark
```
```sh
ls ~/.local/state/pi/sessions
```

## Turn it on or off for good

The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md); the `nixctl` commands are in [nixctl](nixctl.md).

Pi needs Spark, so turn both on together.

1. Go to the repo on `staging`.
   ```sh
   cd /etc/nixos
   git switch staging
   git pull
   ```
2. Turn on Spark, then Pi.
   ```sh
   nixctl enable services/spark
   ```
   ```sh
   nixctl enable apps/pi
   ```
   Why: `enable` flips `my.services.spark.enable = false;` and `my.apps.pi.enable = false;` to `true`. Without Spark the build fails on purpose.
   Check: `grep -n -E 'apps\.pi\.enable|services\.spark\.enable' hosts/nixos/default.nix` shows both `true`.
3. Check the config.
   ```sh
   nixctl check
   ```
   Check: `RESULT: OK`.
4. Commit and push.
   ```sh
   git commit -am "Turn Spark and Pi back on"
   git push
   ```
   Why: `check.yml` builds on runner `nixos`, `promote` moves `main`, Comin switches within about 60 seconds.
   Check: `command -v pi` prints a path, and `curl -fsS http://127.0.0.1:8083/health` answers.

To turn it off again: `nixctl disable apps/pi` (and `nixctl disable services/spark` if Spark should go too), then the same check, commit, push. Note: `disable` deletes the line instead of setting it to `false`, so the comment above it in `hosts/nixos/default.nix` stays alone.

## Change its settings

Edit the files in `/etc/nixos/pi/`. Pi reads that folder directly (`PI_CODING_AGENT_DIR`), so a change applies the next time you start Pi, with no rebuild. Commit and push it on `staging` so it is saved in git.
- Model or endpoint: `pi/models.json`.
- Defaults, packages, thinking level: `pi/settings.json`.
- Extra instructions: `pi/APPEND_SYSTEM.md`.
- Extensions: `pi/extensions/` (a `name.ts` file, or a folder with `index.ts` or a `package.json` `pi.extensions` list).
- Never let Pi start its own llama.cpp (keep `-builtin:llama.cpp` in `settings.json`).

## Troubleshooting

**`pi: command not found`**
- Cause: the module is off (now the case).
- Check: the `grep` line under "Health and logs".
- Fix: turn on Spark and Pi as above.

**Pi starts but every request fails**
- Cause: Spark is down or the key file is unreadable.
- Check:
  ```sh
  systemctl is-active llama-cpp-spark
  ```
  ```sh
  ls -l /run/agenix/llama-api-key
  ```
- Fix: restart Spark; the key file should be group `users`, mode `0440`.

**Build fails with "apps/pi needs services/spark"**
- Fix: `nixctl enable services/spark` too.

## Remove it

It is already off. The config stays in `pi/` in the repo, and sessions and notes stay in `~/.local/state/pi/`. To delete the module entirely, remove `modules/apps/pi.nix` and the `pi/` folder in a commit on `staging` (git history keeps them, so `git revert` brings them back).

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
