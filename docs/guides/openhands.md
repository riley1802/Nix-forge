# OpenHands

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/openhands/` · **Last checked:** 2026-12-14

OpenHands is your coding agent with a web page. You give it a task in a chat; it reads and edits files and runs commands using Qwen4 on Minty. It comes in two copies: the **day** copy and the **night** copy, which runs unattended for the [overnight agent](overnight-agent.md). **Neither ever asks before an action.** What limits them is their container: a wall around its network, root that is nobody on this desktop, and a short list of folders it may touch ([The walls](#the-walls)). Neither can push to GitHub by itself.

## At a glance
| | |
|---|---|
| Day page | https://nixos.taile9f484.ts.net:8100 (tailnet only) |
| Night page | https://nixos.taile9f484.ts.net:8101 (tailnet only; the night's chats show up here) |
| Local ports | 127.0.0.1:8100 and 127.0.0.1:8101 |
| Units | `podman-openhands-day.service`, `podman-openhands-night.service`, `openhands-wall.service`, `openhands-network-day.service`, `openhands-network-night.service`, `openhands-tailnet-check.service`, `openhands-image-day.service`, `openhands-image-night.service`, `openhands-repo-copies.timer`, `openhands-day-configure.service`, `openhands-day-recover.timer`, `openhands-pr-helper.path`; the night's are in [overnight-agent.md](overnight-agent.md) |
| Config | `modules/services/openhands/openhands.nix` |
| Image | `ghcr.io/openhands/agent-canvas:1.54.0`, pinned by digest, plus the tools in `image/tools.list`; both copies get their own build (`openhands-image-day.service`, `openhands-image-night.service`). 4.7 GB base, 6.7 GB with the tools |
| Model | `qwen4-35b-a3b-ista-iq3xxs-q8t-256k` on Minty (PolyStrata, port 8090) |
| Day agent's files | `/home/rileyt/agent-projects`, its own clones (it sees this as `/projects`) |
| Knowledge folder | `/home/rileyt/knowledge-base`, a plain folder both copies write research notes to (`/knowledge-base` inside) |
| Repo copies | `/var/lib/openhands/repos`: Nix-forge and Cassini, refreshed every 10 minutes by `openhands-repo-copies.timer`, read-only in both copies (`/repos` inside) |
| Skills | Riley's 14 skills plus `planning`, in both copies at `~/.agents/skills`; `riley-core.md` is in every chat |
| Network | each copy has its own Podman network, `openhands-day` (`10.90.1.0/24`) and `openhands-night` (`10.90.2.0/24`), both behind the wall (`openhands-wall.service`); the two cannot reach each other |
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
   It says `day copy set: model saved, never asks before an action, phone tools on`.
5. **Print the page's sign-in key.**
   Why: the page asks for it the first time you open it on each device.
   ```sh
   pkexec sed -n 's/^LOCAL_BACKEND_API_KEY=//p' /var/lib/openhands/day/env
   ```
   Check: one line of 64 letters and numbers. Copy it.
6. **Open the page and sign in.**
   Open https://nixos.taile9f484.ts.net:8100, paste the key into **API Key**, press **Next**, then **Skip for now**. Do not press **Connect to OpenHands** (that is their paid cloud).
   Check: the page asks **What do you want to work on?**

## Deploying a change to the container (image, wall, folders)
Do these in order, on the desktop, once per change of this kind. They are why the first deploy is quick and safe.

1. **Build the images first.**
   Why: both copies now run an image built here. A deploy that has to build it waits about 8 minutes, and the deploy check gives up at 10.
   ```sh
   pkexec env "PATH=$PATH" bash "$PWD/modules/services/openhands/image/preload-images.sh"
   ```
   Check: it ends `preload-images: done` and lists `openhands-day` and `openhands-night`.
2. **Check the folder mapping.**
   Why: a container's user is an unused number on the desktop, and the folders it may use are shown to it mapped back to `rileyt`. The probe tries this with a throwaway container before the real ones depend on it.
   ```sh
   pkexec env "PATH=$PATH" bash "$PWD/modules/services/openhands/idmap-probe.sh"
   ```
   Check: it ends `idmap-probe: the mounts work the way openhands.nix writes them.` The output is also saved in `/var/tmp/idmap-probe.log`.
3. **Merge and let it deploy.** The day copy restarts onto its own new network (`openhands-day`). The night copy keeps running as it was, on the old shared network if it was on one, and moves to `openhands-night` at its next start (each night starts it fresh); that start also removes the old shared network. Until then the night copy is exactly as it was before this change.
4. **The walls are proved for you** about a minute after the deploy (see [Proved after every deploy](#proved-after-every-deploy)). No ntfy alert means every check passed. Then start a **New Chat** in OpenHands.

The day copy's saved chats move with it: its data volume is handed to the container's new user number on each start (`:U`). If you ever turn the walls off again, the volume's files have to be handed back to the old user number first; ask Claude to do that.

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

### It never asks
Neither copy stops to ask before a command, a file change or a download. That was your pick on Dec 14, 2026: asking every time took too much attention, and a prompt the model rates itself is a smoke alarm, not a lock. The lock is the container ([The walls](#the-walls)).

- Watch the chat as it works; **Pause** stops it. The agent writes a plan first (`PLAN.md`, below), so you can read what it means to do.
- After a deploy that changes settings, start a **New Chat** in OpenHands. A chat keeps the settings, skills and notes it started with.

### The walls
Both copies run behind the same four walls. They only work together, so the copies will not start without the network wall (`openhands-wall.service`).

1. **Root is nobody.** `sudo` works inside the container, but root there is an unused number on this desktop (`--userns=auto`), so a break-out is nobody, not you.
2. **Only these folders.** `/projects` (its own work), `/knowledge-base` (research notes), `/repos` (read-only copies of Nix-forge and Cassini), and the phone tools. Files it writes into `/projects` and `/knowledge-base` land owned by `rileyt` (the night's own folder: by `openhands`). It cannot see the rest of `/home/rileyt`.
3. **The network.** The internet and GitHub are open. Closed: the home network, the tailnet and this desktop itself (`100.64.0.0/10`, `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`), except PolyStrata on Minty (port 8090), SearXNG (8888) and Crawl4AI (11235) by this desktop's tailnet name, and the phone gate. Blocked calls fail at once. The two copies are on separate networks and cannot reach each other (not even the night copy's agent server on port 8000).
4. **GitHub.** The day copy reads with a read-only token (`GH_TOKEN`) and asks the pull request helper to open PRs. The night copy has no token inside.

Each copy is told this in a short note it always reads (`modules/services/openhands/notes/`). What it does not stop: the agent can still delete or ruin everything in its own folders and the knowledge folder, and what it reads from the internet can mislead it. Keep your own work out of those folders.

#### Proved after every deploy
The desktop proves the walls by itself, from inside both running containers, after each deploy that changes the system: `openhands-verify.service` runs `verify-boundaries.sh` as root, started right after `deploy-report@` (about a minute after the switch). It changes nothing that stays. Your picks (Dec 15 2026):
- **Quiet when it passes.** Any `FAIL`, or a verify that cannot run, sends one ntfy message on the **deploy** topic: "OpenHands verify failed after a deploy", with the `passed / failed` line and the first `FAIL` lines. Nothing goes on GitHub, and a failed check never shows as a failed unit, so it does not turn `deploy/desktop` red.
- **It waits for the night.** If a deploy lands while the night run is going, verify leaves `/run/openhands-verify.pending` and runs when the night run ends.
- **The result:** `/var/log/openhands-verify/latest.log` (and `previous.log`), readable without root. From Minty:
  ```sh
  ssh rileyt@nixos.taile9f484.ts.net tail -n 3 /var/log/openhands-verify/latest.log
  ```
  Check: the last line says `passed: N   failed: 0`. The whole log: the same command with `cat` instead of `tail -n 3`. If a line says `FAIL`, send the log to Claude.
- **Run it now** (on the desktop, needs your password): `pkexec systemctl start openhands-verify.service`. It uses the deployed copy of the script, not your checkout.

To run your checkout's copy by hand instead (needs your password, prints as it goes):
```sh
pkexec env "PATH=$PATH" bash "$PWD/modules/services/openhands/verify-boundaries.sh"
```
That log is `/var/tmp/openhands-boundaries.log`.

The network rules alone, with no root and no real network (a throwaway lab):
```sh
nix shell nixpkgs#nftables nixpkgs#iproute2 nixpkgs#python3 nixpkgs#util-linux -c bash modules/services/openhands/wall/test-wall.sh
```
Check: `test-wall: every door and every wall behaves`.

### What the agent can and can't do
- It can read and change anything in its own folder, write research notes to `/knowledge-base`, read the repo copies, use the internet, and use the three machine-local services above.
- It cannot reach your other machines, your other desktop ports, the home network, the rest of your home folder, or any key or password. It cannot push to GitHub.
- It can use `sudo` inside its container (to install a package, for example). Root's writes into `/projects` and `/knowledge-base` are refused, because those folders belong to its normal user.
- It can read this page's sign-in key from its own terminal, and with it could change its own settings (even switch asking back on). That does not widen what the container can reach.
- Treat what it reads on the web as untrusted: it can mislead the model. The walls decide what a misled model can do.

### Tools inside the container
Both copies have the same tools, from one list: `modules/services/openhands/image/tools.list`. Zip and unzip, 7-Zip, `uv`, Rust (rustc, cargo), `ripgrep`, `fd`, `jq`, Java 21, Gradle 9.9.2 and the Android SDK (platform 37, build tools 36), versions taken from Cassini's build files. To add a tool, add one line to the list (the file says how) and run `bash modules/services/openhands/image/verify-tools.sh` on the desktop; it builds the image and runs every tool's check. The next deploy builds the new image and both copies pick it up when they next start.

### Skills, the plan and the knowledge folder
- Riley's 14 skills, and a `planning` skill, are in both copies. `riley-core.md` (who you are, how to talk to you) is in every chat.
- The planning skill tells the agent to write a thorough plan to `PLAN.md` in the task's folder before it changes anything, then follow it as a checklist and tick items off. `PLAN.md` never goes in a commit: git ignores it in every repo inside the container.
- Research notes go in `/home/rileyt/knowledge-base` with their source links. It is a plain folder with no history; searching it with a re-ranker comes later (roadmap).

### Phone tools in the day copy
The day copy has the night copy's phone tools, with the same limits: the emulator, and the Fold only when it is plugged in. No Maestro. Both use one key that can only run the phone gate. In the day copy they are an MCP server called `nixforge-phone`. That is the only MCP server Nix ever adds, changes or removes: one you add yourself on the page (even one called `mobile`) is left exactly as you made it. See [overnight-agent.md](overnight-agent.md#screen-tests).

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
Nix sets the model, the 200,000-token summarising point, the timeouts (30 minutes for a reply, 10 minutes of silence for a command), the no-prompts setting and the `nixforge-phone` MCP server. You can change them on the page, but they are put back the next time the day copy restarts. To change one for good, edit `modules/services/openhands/configure.py`.

### When a chat fills the model's memory
If a chat stops with a message that it `exceeds the context window`, a timer summarises it and starts it again within about a minute, at most 3 times per chat.

### After an OpenHands update
The build refuses a new image line until the skills and pull request instructions have been checked against it (every chat must still get `riley-core.md` and the skill list). On a machine with Docker or Podman, from the repo:
```sh
pkexec env CONTAINER=podman bash "$PWD/modules/services/openhands/test-image.sh"
```
Check: `test-image: passed; wrote tested-image`. Commit `tested-image` with the new image line.

Both copies run their own build of that image with the tools list and `ssh` added (see Tools inside the container); `bash modules/services/openhands/image/verify-tools.sh` runs every tool's check in a fresh build.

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
A deploy restarts the day copy if its settings changed. It does not restart the night copy, and a change to the wall's rules is a reload, not a restart.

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

The walls, as proved after the last deploy. The log needs no root (from Minty, put `ssh rileyt@nixos.taile9f484.ts.net` in front):
```sh
tail -n 3 /var/log/openhands-verify/latest.log
```
What the service did last time (the system journal; without root it shows only if your user may read it):
```sh
journalctl -u openhands-verify.service -n 20 --no-pager
```
It says `passed: N   failed: 0`, `failed (exit …)`, or that it waits for the night run.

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

**A copy will not start**
Both copies need the wall and their network first:
```sh
systemctl status openhands-wall.service openhands-network-day.service openhands-network-night.service --no-pager
```
```sh
journalctl -u podman-openhands-day.service -b -n 30 --no-pager
```
`openhands-wall.service` failed: its rules are in `modules/services/openhands/wall/wall.nft.in`; `nft list table inet openhands_wall` shows what is loaded. A copy that will not start without its wall is on purpose.

**`openhands-tailnet-check.service` is red (and ntfy told you)**
The desktop's tailnet address is not the one in the options, so SearXNG and Crawl4AI do not answer inside the containers. The message says both addresses:
```sh
journalctl -u openhands-tailnet-check.service -n 5 --no-pager
```
Set `my.services.openhands.wall.desktopTailnetIp` in `hosts/nixos/default.nix` to the address it names. It is checked again each time a copy starts, at boot and at the start of each night, and goes green by itself once it matches. The copies keep running meanwhile.

**A network is wrong ("Stop it first")**
`openhands-network-day.service` made the network again because an option changed, but a container was on it. Stop that copy (`pkexec systemctl stop podman-openhands-day.service`), then start it.

**A copy's image did not build**
```sh
journalctl -u openhands-image-day.service -n 40 --no-pager
```
It needs the internet. The usual cause after a change to `image/tools.list` is a package name apt does not know; run `bash modules/services/openhands/image/verify-tools.sh` to see which.

**A chat cannot write to its folder, or files have the wrong owner**
Check the folder's mapping with `pkexec env "PATH=$PATH" bash "$PWD/modules/services/openhands/idmap-probe.sh"` (it tries the option the module uses on a throwaway container and saves its log).

**The repo copies are stale**
```sh
journalctl -u openhands-repo-copies.service -n 20 --no-pager
```
It refreshes every 10 minutes with the day token. A repo that fails keeps its last good copy.

**The page wants the key again**
That is normal on a new browser or device. Run step 5 again.

## Remove it
1. Delete the `enable` line (see above) and let it deploy.
2. The containers' networks stay until you remove them: `pkexec podman network rm openhands-day openhands-night`.
3. To also delete chats and keys (this cannot be undone):
   ```sh
   pkexec podman volume rm openhands-day-data openhands-night-data
   ```
   ```sh
   pkexec rm -r /var/lib/openhands
   ```
   Your knowledge folder (`/home/rileyt/knowledge-base`) is not touched.

## Tested
Run on your desktop on Dec 13, 2026 (the day copy before this change): the page loads, the container reaches Minty, a real Qwen4 chat ran a command without asking, a high-risk one stopped to ask, and a 200-second command finished.

Run on your desktop, Dec 13, 2026: both tokens saved, and the night token could list issues. The permission test added after that: stand-ins, plus its issue and pull request parts against the real GitHub; its branch part has not run against the real GitHub yet. Checked in the cloud only, not yet on your desktop: the pull request helper (stand-in cases, and one run under a real systemd where it opened a stand-in PR out of a locked home folder). After the deploy: ask a day chat for a test PR, and ask it to `git push`, which GitHub should refuse.
