# OpenHands

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/openhands/` · **Last checked:** 2026-12-13

OpenHands is your coding agent with a web page. You give it a task in a chat; it reads and edits files and runs commands using Qwen4 on Minty. It comes in two copies: the **day** copy asks you only before actions it rates high-risk, the **night** copy runs unattended for the [overnight agent](overnight-agent.md). Neither can push to GitHub by itself.

## At a glance
| | |
|---|---|
| Day page | https://nixos.taile9f484.ts.net:8100 (tailnet only) |
| Night page | https://nixos.taile9f484.ts.net:8101 (tailnet only; the night's chats show up here) |
| Local ports | 127.0.0.1:8100 and 127.0.0.1:8101 |
| Units | `podman-openhands-day.service`, `podman-openhands-night.service`, `openhands-day-configure.service`, `openhands-day-recover.timer`, `openhands-pr-helper.path`; the night's are in [overnight-agent.md](overnight-agent.md) |
| Config | `modules/services/openhands/openhands.nix` |
| Image | `ghcr.io/openhands/agent-canvas:1.54.0`, pinned by digest, about 6.6 GB |
| Model | `qwen4-35b-a3b-ista-iq3xxs-q8t-256k` on Minty (PolyStrata, port 8090) |
| Day agent's files | `/home/rileyt/agent-projects`, its own clones (it sees this as `/projects`) |
| Chats and settings | Podman volumes `openhands-day-data`, `openhands-night-data` |
| Secrets | `/var/lib/openhands/day/env`, `/var/lib/openhands/night/env`, `/var/lib/openhands/polystrata.key`, `/var/lib/openhands/github-write.token` (not in git) |

## Hook it up
Do these once, on the desktop, with Minty awake and PolyStrata running.

1. **Wait for the first start.**
   Why: the first start downloads about 6.6 GB.
   ```sh
   curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8100/canvas/
   ```
   Check: it prints `200`.
2. **Check the day copy can reach Minty.**
   Why: the agent runs in a container, and the model is on the other machine.
   ```sh
   pkexec podman exec openhands-day curl -sS -m 20 https://rileys-minty.taile9f484.ts.net:8090/health
   ```
   Check: you get an answer, not a `curl:` error. If you get an error, stop and send it to Claude.
3. **Make the two GitHub tokens.**
   Why: a token is a password with limited powers. One lets the night script write; one only lets the day agent read. Make each on github.com:
   1. Click your profile picture (top right), then **Settings**.
   2. In the left menu, at the very bottom, click **Developer settings**.
   3. Click **Personal access tokens**, then **Fine-grained tokens**, then **Generate new token**.
   4. **Token name** and **Description**: from the table below.
   5. **Expiration**: your pick. When it runs out, make a new one and run step 4 again.
   6. **Repository access**: **Only select repositories**, then pick `Nix-forge` and `Cassini`.
   7. **Permissions**: press **Add permissions**, tick the ones in the table, then set the access shown. Picking the repositories alone grants none of them.
   8. **Generate token**. Keep the page open: GitHub shows the token only once.

   | Token name | Description | Permissions |
   |---|---|---|
   | `openhands-overnight` | Night script: push overnight/ branches, open PRs, file issues, read check results | Contents, Pull requests, Issues: **Read and write**. Actions: **Read-only** |
   | `openhands-day-read` | Day agent: read repos, issues, PRs and check results | Contents, Pull requests, Issues, Actions: **Read-only** |

   Check: both show in the Fine-grained tokens list.
4. **Save the keys on the desktop.**
   Why: PolyStrata refuses calls without its key, and GitHub without a token. The command copies the model key from Minty, then **waits** for each token. Nothing you paste is shown.
   ```sh
   pkexec openhands-keys
   ```
   When it says `NIGHT token`, copy the night token, paste it into the waiting command and press Enter. Do the same when it says `DAY token`. Never paste a token into a chat.
   The command tests each token on both repos without changing anything: the night token must be able to write, the day token must not. A token that fails is not saved, and the command names what is wrong.

   To test the saved tokens again later, run it and only press Enter at both questions.

   Check: it prints `Night token saved.`, `Day token saved.` and `Done:` (`already saved: it passes.` if you pressed Enter). Then:
   ```sh
   journalctl -u openhands-day-configure.service -n 5 --no-pager
   ```
   It says `day copy set: model saved, asks before risky actions`.
5. **Print the page's sign-in key.**
   Why: the page asks for it the first time you open it on each device.
   ```sh
   pkexec sed -n 's/^LOCAL_BACKEND_API_KEY=//p' /var/lib/openhands/day/env
   ```
   Check: one line of 64 letters and numbers. Copy it.
6. **Open the page and sign in.**
   Open https://nixos.taile9f484.ts.net:8100, paste the key into **API Key**, press **Next**, then **Skip for now**. Do not press **Connect to OpenHands** (that is their paid cloud).
   Check: the page asks **What do you want to work on?**

## Use it
### Open a project
The agent works only in its own folder, `/home/rileyt/agent-projects`. It cannot see your `/home/rileyt/projects`. A new chat starts in a private scratch folder unless you pick a project.

1. **Give it its own clone** (once per project).
   Why: the agent needs a copy that is not the one you work in.
   ```sh
   git clone https://github.com/riley1802/Nix-forge.git /home/rileyt/agent-projects/Nix-forge
   ```
   ```sh
   git clone https://github.com/riley1802/Cassini.git /home/rileyt/agent-projects/Cassini
   ```
   Check: `ls /home/rileyt/agent-projects` lists both.
   Always clone from GitHub. A clone or hard-link copy made from your own folder shares files with it, and the agent could change them.
2. **Add it to the page.**
   **Open Workspace** → **Select a workspace** → **+ Add Workspace** → **/projects** → **Add all subdirectories**.
   Check: the list shows the project names.
3. **Pick one.**
   Choose it in the list and press **Confirm**.
   Check: the project's name shows under the message box.

### Treat that folder as the agent's, not yours
The agent can write anything in it, including a project's `.git` folder. Git or a script **you** run there would run its code as you, with your GitHub login.

- Don't run git, scripts or builds in `agent-projects`. Cloning into a new folder, as above, is the one safe git command.
- Don't open it in an editor or Claude Code (they run git on their own).
- To see what it changed, ask it in the chat to show you the diff.
- It can pull (with its read-only token) but not push. It opens pull requests by asking, see below.

### When it asks you
Most actions just run. Qwen4 rates each one, and only a **high-risk** one (or one it did not rate) stops with **Do you want to continue with this action?** Its instructions count things like changing system settings, deleting important files, running downloaded code and sending your data out.

- Read it (click the line above to expand it). **Continue** (Ctrl+Enter) runs it. **Cancel** stops it.
- The rating is the model judging its own action. It can get it wrong, so treat the prompt as a smoke alarm, not a lock. What really limits the agent is what its container can reach (below).
- A chat keeps the setting it started with. After a change, start a **New Chat**.

### What the agent can and can't do
- It can read and change anything in `/home/rileyt/agent-projects`, and use the internet and your tailnet from inside its container.
- It cannot become root, and nothing else in your home folder is shared with it.
- It can read this page's sign-in key from its own terminal, and with it could change its own settings. If a prompt mentions `API_KEY`, `/api/settings` or `confirmation_mode` and you did not ask for that, press **Cancel**. Nothing promises it will be rated high-risk.
- On GitHub it can only read. Its token is in its terminal as `GH_TOKEN`; treat what it can read as seen by the model.

### Pull requests from the day agent
Ask it in the chat: "open a pull request". It commits on an `agent/...` branch and leaves a request file in `agent-projects/.pr-requests/`. `openhands-pr-helper` on the desktop pushes that branch, opens the PR and writes the answer next to the request.

- Only Nix-forge and Cassini, only `agent/` branches, never a force push, never a merge.
- It does not publish changes under `.github`, `.githooks`, `secrets`, `tools`, `flake.nix` and `flake.lock`. It posts them as an issue "Needs your ok: ..." for you to read; nothing is applied.
- You merge on GitHub as usual.
- What happened:
  ```sh
  journalctl -u openhands-pr-helper.service -n 20 --no-pager
  ```

### Settings that come back
Nix sets the model, the 200,000-token summarising point, the timeouts (30 minutes for a reply, 10 minutes of silence for a command) and ask-on-high-risk. You can change them on the page, but they are put back the next time the day copy restarts. To change one for good, edit `modules/services/openhands/configure.py`.

### When a chat fills the model's memory
If a chat stops with a message that it `exceeds the context window`, a timer summarises it and starts it again within about a minute, at most 3 times per chat. It keeps its approval setting.

### After an OpenHands update
The build refuses a new image line until the pull request instructions have been checked against it. On a machine with Docker or Podman, from the repo:
```sh
pkexec env CONTAINER=podman bash "$PWD/modules/services/openhands/test-image.sh"
```
Check: `test-image: passed; wrote tested-image`. Commit `tested-image` with the new image line.

The night copy runs its own build of the image with `ssh` added, for the phone tools ([Overnight agent](overnight-agent.md#screen-tests)).

## Start, stop, restart
Each asks for your password. For the night copy, put `night` in place of `day`.
```sh
pkexec systemctl restart podman-openhands-day.service
```
```sh
pkexec systemctl stop podman-openhands-day.service
```
```sh
pkexec systemctl start podman-openhands-day.service
```
Check:
```sh
systemctl is-active podman-openhands-day.service
```
A deploy restarts the day copy if its settings changed. It does not restart the night copy.

## Health and logs
```sh
systemctl status podman-openhands-day.service --no-pager
```
```sh
journalctl -u podman-openhands-day.service -b -n 50 --no-pager
```
```sh
systemctl list-timers openhands-day-recover.timer --no-pager
```
```sh
journalctl -u openhands-day-recover.service -b -n 20 --no-pager
```
The last one is empty until a chat has had to be resumed.

## Turn it on or off for good
The line is `my.services.openhands.enable = true;` in `hosts/nixos/default.nix`. Remove it in a PR and the next deploy takes both copies away. Chats, keys and your projects stay on disk.

## Change its settings
In `hosts/nixos/default.nix`:

| Option | Default |
|---|---|
| `my.services.openhands.day.port` | `8100` |
| `my.services.openhands.day.projectsDir` | `/home/rileyt/agent-projects` (keep it apart from folders where you run git) |
| `my.services.openhands.night.port` | `8101` |

The model name and Minty's address are at the top of `openhands.nix`.

## Troubleshooting
**`openhands-keys` says it could not copy the key**
Minty is asleep, or `ssh` to it needs something from you. Check:
```sh
ssh -o BatchMode=yes laptop true && echo ok
```
If it does not print `ok`, run `ssh laptop` once and answer what it asks, then see [ssh.md](ssh.md).

**`openhands-keys` says a token was not accepted**
The lines above name the repo and what is wrong:
- `cannot see it`: the token was mistyped, has expired, or misses that repository. Make it again (step 3).
- `cannot read` or `cannot write` a permission: on github.com open the token, **Edit**, **Add permissions**, set the access from step 3's table, **Update token**. The token stays the same: run step 4 and only press Enter.
- `can write ..., and must be read only` (day token): set that permission to **Read-only**, the same way.
- `could not test`: GitHub gave an unexpected answer. Try again in a minute.

**A pull request never appears**
Read the `.result` file in `agent-projects/.pr-requests/`, or the journal above. If neither exists:
```sh
systemctl is-active openhands-pr-helper.path
```
`failed` or `inactive` (it stops itself after 20 starts in 10 minutes, so a stuck request cannot run for ever). Delete the request files, then:
```sh
pkexec systemctl reset-failed openhands-pr-helper.service openhands-pr-helper.path
```
```sh
pkexec systemctl restart openhands-pr-helper.path
```

**The page says the LLM isn't set up**
Step 4 has not run. Run `pkexec openhands-keys`, then reload the page.

**Every reply fails to connect**
Minty is asleep or PolyStrata is stopped (see [polystrata.md](polystrata.md)). Then run step 2 again.

**Minty's tailnet address changed**
The container has it written in. Update `modelHostIp` in `openhands.nix`.

**The page wants the key again**
That is normal on a new browser or device. Run step 5 again.

## Remove it
1. Delete the `enable` line (see above) and let it deploy.
2. To also delete chats and keys (this cannot be undone):
   ```sh
   pkexec podman volume rm openhands-day-data openhands-night-data
   ```
   ```sh
   pkexec rm -r /var/lib/openhands
   ```

## Tested
Run on your desktop on Dec 13, 2026 (the day copy before this change): the page loads, the container reaches Minty, a real Qwen4 chat ran a command without asking, a high-risk one stopped to ask, and a 200-second command finished.

Run on your desktop, Dec 13, 2026: both tokens saved, and the night token could list issues. The permission test added after that: stand-ins, plus its issue and pull request parts against the real GitHub; its branch part has not run against the real GitHub yet. Checked in the cloud only, not yet on your desktop: the pull request helper (stand-in cases, and one run under a real systemd where it opened a stand-in PR out of a locked home folder). After the deploy: ask a day chat for a test PR, and ask it to `git push`, which GitHub should refuse.
