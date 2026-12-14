# OpenHands

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/openhands/` · **Last checked:** 2026-12-13

OpenHands is your coding agent with a web page. You give it a task in a chat; it reads and edits files and runs commands using Qwen4 on Minty. It comes in two copies: the **day** copy asks you only before actions it rates high-risk, the **night** copy is for unattended runs. Right now only the day copy is set up. The night copy starts but nothing drives it yet.

## At a glance
| | |
|---|---|
| Day page | https://nixos.taile9f484.ts.net:8100 (tailnet only) |
| Night page | https://nixos.taile9f484.ts.net:8101 (tailnet only; no model set yet) |
| Local ports | 127.0.0.1:8100 and 127.0.0.1:8101 |
| Units | `podman-openhands-day.service`, `podman-openhands-night.service`, `openhands-day-configure.service`, `openhands-day-recover.timer` |
| Config | `modules/services/openhands/openhands.nix` |
| Image | `ghcr.io/openhands/agent-canvas:1.54.0`, pinned by digest, about 6.6 GB |
| Model | `qwen4-35b-a3b-ista-iq3xxs-q8t-256k` on Minty (PolyStrata, port 8090) |
| Day agent's files | `/home/rileyt/agent-projects`, its own clones (it sees this as `/projects`) |
| Chats and settings | Podman volumes `openhands-day-data`, `openhands-night-data` |
| Secrets | `/var/lib/openhands/day/env`, `/var/lib/openhands/night/env`, `/var/lib/openhands/polystrata.key` (not in git) |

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
3. **Fetch the model's key.**
   Why: PolyStrata refuses calls without it. This copies it from Minty without showing it, then saves the model and approval settings.
   ```sh
   pkexec openhands-keys
   ```
   Check:
   ```sh
   journalctl -u openhands-day-configure.service -n 5 --no-pager
   ```
   It says `day copy set: model saved, asks before risky actions`.
4. **Print the page's sign-in key.**
   Why: the page asks for it the first time you open it on each device.
   ```sh
   pkexec sed -n 's/^LOCAL_BACKEND_API_KEY=//p' /var/lib/openhands/day/env
   ```
   Check: one line of 64 letters and numbers. Copy it.
5. **Open the page and sign in.**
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
- It can't pull or push yet (no GitHub token until a later change). For a fresh copy, clone into a new folder name.

### When it asks you
Most actions just run. Qwen4 rates each one, and only a **high-risk** one (or one it did not rate) stops with **Do you want to continue with this action?** Its instructions count things like changing system settings, deleting important files, running downloaded code and sending your data out.

- Read it (click the line above to expand it). **Continue** (Ctrl+Enter) runs it. **Cancel** stops it.
- The rating is the model judging its own action. It can get it wrong, so treat the prompt as a smoke alarm, not a lock. What really limits the agent is what its container can reach (below).
- A chat keeps the setting it started with. After a change, start a **New Chat**.

### What the agent can and can't do
- It can read and change anything in `/home/rileyt/agent-projects`, and use the internet and your tailnet from inside its container.
- It cannot become root, and nothing else in your home folder is shared with it.
- It can read this page's sign-in key from its own terminal, and with it could change its own settings. If a prompt mentions `API_KEY`, `/api/settings` or `confirmation_mode` and you did not ask for that, press **Cancel**. Nothing promises it will be rated high-risk.
- It has no GitHub token yet, so it cannot push or open PRs. That comes with a later change.

### Settings that come back
Nix sets the model, the 200,000-token summarising point, the timeouts (30 minutes for a reply, 10 minutes of silence for a command) and ask-on-high-risk. You can change them on the page, but they are put back the next time the day copy restarts. To change one for good, edit `modules/services/openhands/configure.py`.

### When a chat fills the model's memory
If a chat stops with a message that it `exceeds the context window`, a timer summarises it and starts it again within about a minute, at most 3 times per chat. It keeps its approval setting.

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

**The page says the LLM isn't set up**
Step 3 has not run. Run `pkexec openhands-keys`, then reload the page.

**Every reply fails to connect**
Minty is asleep or PolyStrata is stopped (see [polystrata.md](polystrata.md)). Then run step 2 again.

**Minty's tailnet address changed**
The container has it written in. Update `modelHostIp` in `openhands.nix`.

**The page wants the key again**
That is normal on a new browser or device. Run step 4 again.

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
Not run on your desktop yet. On Dec 13, 2026 the same pinned image was run with Docker in a test machine, with a stand-in in place of Qwen4: the settings saved, a low-risk command ran by itself and a high-risk one stopped to ask, an approved 200-second command finished, a full-context error was resumed, the API refused calls without the key, and links planted in the agent's folder gave it nothing in `/home/rileyt/projects`. Still unchecked: Podman, the route to Minty, fetching the key over ssh, the real Qwen4, and the tailnet addresses.
