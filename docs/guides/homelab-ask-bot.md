# homelab-ask-bot (Discord DM helper)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/homelab-ask-bot.nix` · **Last checked:** 2026-12-06

A small Discord bot that lets you DM questions to your homelab. It forwards each DM from your own Discord account to the "Ask My Homelab" workflow in [n8n](n8n.md) on this computer and replies in the same DM with n8n's answer.

## At a glance
| | |
|---|---|
| Address | none (connects out to Discord; no open port, no Funnel) |
| Local port | none of its own. It calls n8n at `http://127.0.0.1:5678/webhook/ask-homelab` |
| Unit | `homelab-ask-bot.service` |
| Config | `modules/services/homelab-ask-bot.nix`, source `packages/homelab-ask-bot/` (Rust) |
| Data | none |
| Secrets | `~/.config/homelab-ask-bot/discord-token`, `~/.config/homelab-ask-bot/allowed-user-id`, `~/.config/homelab-ask-bot/ask-key` (not in git, mode 600) |

## How it's set up
Sources: `modules/services/homelab-ask-bot.nix`, `packages/homelab-ask-bot/src/main.rs`, README section "homelab-ask-bot".

- The bot connects to Discord's gateway (outbound only) asking only for direct-message events. It ignores everything except a DM from the one user ID in `allowed-user-id`; messages in servers, from bots, from anyone else, or empty are skipped (others are logged as "ignored a DM from another user").
- For each DM it POSTs `{"question": "...", "message_id": "..."}` to `ASK_WEBHOOK_URL` = `http://127.0.0.1:5678/webhook/ask-homelab`, with the header `X-Ask-Key` set to the `ask-key` value. n8n must answer `{"answer": "..."}`.
- While waiting it keeps Discord's "typing..." showing (every 8 s). It gives up after 10 minutes. Long answers are split into pieces of at most 2,000 characters; the first piece is a reply to your message. Answers never ping anyone (no @mentions).
- The webhook URL must point at this computer (`http://127.0.0.1:` or `http://localhost:`); the bot refuses anything else.
- The three secret files are read by systemd (`LoadCredential`) before the sandbox starts; the bot itself never sees your home folder. It runs as a throwaway user (`DynamicUser`), no files, no devices, 256 MB memory cap, and restarts 30 s after any exit.
- The program is also on your PATH as `homelab-ask-bot`, so you can test the n8n half from a terminal without Discord.
- The n8n "Ask My Homelab" workflow itself is not in this repo; what it does with the question is not confirmed from the config.

## Hook it up
1. Task: make the bot in the Discord Developer Portal (in a web browser). Why: you need its bot token. Exact portal steps are Discord's, not from this repo: create an application, open its Bot page, reset/copy the token. The bot only uses the direct-messages intent; whether a portal toggle is also needed for DMs is not confirmed from the config. Check: you have the token copied.
2. Task: create the folder. Why: the three files live there. Check: `ls -ld ~/.config/homelab-ask-bot` shows `drwx------`.
```sh
mkdir -p ~/.config/homelab-ask-bot && chmod 700 ~/.config/homelab-ask-bot
```
3. Task: save the bot token. Run the command first (it waits), then paste the token, press Enter, then Ctrl+D. Why: the value never shows on screen and the file is private. Check: `ls -l ~/.config/homelab-ask-bot` shows `-rw-------` for `discord-token`.
```sh
(umask 077; cat > ~/.config/homelab-ask-bot/discord-token)
```
4. Task: save your own Discord user ID the same way (a number). Why: only DMs from this ID are answered. In Discord, copying your user ID needs Developer Mode (Discord's setting, not from this repo). Check: same as above for `allowed-user-id`.
```sh
(umask 077; cat > ~/.config/homelab-ask-bot/allowed-user-id)
```
5. Task: save the shared key that the n8n webhook checks. Why: n8n rejects calls without the right `X-Ask-Key`. It must be the same value the n8n workflow expects. Check: same as above for `ask-key`.
```sh
(umask 077; cat > ~/.config/homelab-ask-bot/ask-key)
```
6. Task: restart the bot so it reads the files. Check: the journal says "connected to Discord as ...".
```sh
sudo systemctl restart homelab-ask-bot.service
```
7. Task: invite or open a DM with the bot in Discord. Sharing a server with the bot (or another way to open a DM with it) is Discord's side, not confirmed from the config.

## Use it
1. Task: DM the bot a question in Discord. Check: "typing..." shows, then the answer arrives as a reply.
2. Task: test only the n8n half from a terminal (no Discord). Why: tells you if n8n or Discord is the problem. Check: n8n's answer is printed. This runs the n8n workflow for real.
```sh
HOMELAB_ASK_BOT_ASK_KEY_FILE=$HOME/.config/homelab-ask-bot/ask-key homelab-ask-bot --ask "what is running on the desktop?"
```

## Start, stop, restart
These ask for your password.
```sh
sudo systemctl restart homelab-ask-bot.service
```
```sh
sudo systemctl stop homelab-ask-bot.service
```
```sh
sudo systemctl start homelab-ask-bot.service
```
Check:
```sh
systemctl is-active homelab-ask-bot.service
```

## Health and logs
```sh
systemctl status homelab-ask-bot.service --no-pager
```
```sh
journalctl -u homelab-ask-bot.service -n 50 --no-pager
```
Good lines: "homelab-ask-bot started; forwarding DMs from user ...", "connected to Discord as ...", "answered message ... (N chars)". Secrets are never logged.
```sh
nixctl logs homelab-ask-bot.service
```
Is n8n up:
```sh
systemctl is-active n8n.service
```
The secret files exist (names and modes only):
```sh
ls -l ~/.config/homelab-ask-bot
```

## Turn it on or off for good
The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md).

The line is in `hosts/nixos/default.nix`: `my.services.homelab-ask-bot.enable = true;`. This module is one file, so nixctl works.

1. Task: go to the repo clone on `staging`. Check: `git status` says "On branch staging".
```sh
cd /etc/nixos && git switch staging && git pull
```
2. Task: switch it. Check: `git diff` shows the line changed or removed.
```sh
nixctl disable services/homelab-ask-bot
```
(or `nixctl enable services/homelab-ask-bot`)
3. Task: commit and push; `check.yml` builds, `promote` moves `main`. Check: green run in the Actions tab.
```sh
git commit -am "homelab-ask-bot: off" && git push
```
4. Task: wait about a minute for Comin. Check:
```sh
systemctl is-active homelab-ask-bot.service
```

## Change its settings
- Webhook URL: `environment.ASK_WEBHOOK_URL` in the module (must stay on `127.0.0.1`).
- Secrets: overwrite a file with the same `cat >` command as in "Hook it up", then restart the bot.
- Timeout (10 minutes) and message size are constants in `packages/homelab-ask-bot/src/main.rs`.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Unit keeps restarting, log: "cannot read credential ..." or "credential ... is empty" | A secret file missing or empty | `ls -l ~/.config/homelab-ask-bot` | Save the file (Hook it up), restart |
| Log: "allowed-user-id must be a number" | Wrong value in `allowed-user-id` | none (do not print secrets) | Save your numeric Discord ID again |
| Log: "gateway error (reconnecting)" over and over | Bad bot token or no internet | journal | Reset the token in the Discord portal and save it again |
| Bot ignores you; log: "ignored a DM from another user" | Your ID differs from `allowed-user-id` | journal | Save the right ID |
| Reply: "I couldn't reach n8n on the desktop. Is n8n running?" | n8n down | `systemctl is-active n8n.service` | Start n8n (see [n8n](n8n.md)) |
| Reply: "n8n answered with an error (HTTP N)" | Workflow inactive, wrong key, or workflow error | n8n's Executions list for Ask My Homelab | Fix the workflow or the `ask-key` |
| Reply: "n8n answered, but not in the expected shape." | Workflow doesn't return `{"answer": "..."}` | n8n execution | Make the last node respond with that JSON |
| Reply: "I gave up after 10 minutes ..." | Workflow too slow | n8n execution | Speed up the workflow |

## Remove it
1. Turn it off (above).
2. What stays: the three files in `~/.config/homelab-ask-bot/`, the bot in the Discord portal, and the n8n workflow.
3. To delete the secrets:
```sh
rm -r ~/.config/homelab-ask-bot
```
4. To get it back: turn it on, and if you deleted the files, redo "Hook it up" steps 2 to 6.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
