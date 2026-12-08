# Qwen connector for Claude (qwen-mcp)

**Device:** Minty · **Hand-made, files in `minty/qwen-mcp/`** · **Last checked:** 2026-12-08

The Qwen connector lets Claude (the app, including its cloud threads) ask Qwen4 and Qwen3.6 on Minty a question, or have Qwen Code read a folder and answer, without starting a Claude Code session. Claude can't reach the tailnet from the cloud, so the connector is the one part of Minty that is public: Tailscale Funnel puts it on the internet, and a GitHub sign-in that only lets your GitHub account in guards it.

It is read-only: Qwen Code runs in plan mode (it reads and answers; it can't change files or run commands), and only inside the folders you allow.

## At a glance
| | |
|---|---|
| Connector URL (what you give Claude) | https://rileys-minty.taile9f484.ts.net/mcp (public, through Funnel) |
| Sign-in | GitHub, through your own GitHub OAuth App. Only GitHub account id `219228115` (riley1802) gets in; every other account is refused |
| Listens on | `127.0.0.1:8096` (loopback only); Funnel passes port 443 to it |
| Tools Claude gets | `ask_qwen` (one question to Qwen4 or Qwen3.6), `qwen_code` (Qwen Code reads a folder and answers), `minty_status` (PolyStrata up?, GPU use, allowed folders) |
| Models | `coding` = `qwen4-35b-a3b-ista-iq3xxs-q8t`, `prose` = `qwen3.6-35b-a3b-ud-q3_k_m`, through PolyStrata on `127.0.0.1:8090` with its key |
| Folders Qwen Code may read | `~/Nix-forge` (default; `QWEN_MCP_WORKSPACES`) |
| Qwen Code limits | plan mode, 40 tool calls, 4 minutes by default, 8 at most (`QWEN_MCP_MAX_CODE_MINUTES`) |
| Unit | `qwen-mcp.service` (user: use `systemctl --user`) |
| Settings | `~/.config/qwen-mcp/qwen-mcp.env` |
| Secrets | `~/.config/qwen-mcp/github-client-id`, `github-client-secret`, `jwt-signing-key` (folder 700, files 600, never in Git) |
| Program | `~/.local/lib/qwen-mcp/` (`qwen_mcp.py`, its own Python venv with FastMCP 4.2.7) |
| Homepage | AI group, card "Qwen connector" |

## How it's set up
```mermaid
flowchart LR
  C[Claude, cloud] -- HTTPS, Funnel :443 --> F[Tailscale Funnel on Minty]
  F --> M[qwen-mcp :8096, loopback]
  M -- sign-in --> G[GitHub OAuth App]
  M -- ask_qwen --> P[PolyStrata :8090]
  M -- qwen_code, plan mode --> Q[Qwen Code] --> P
```

- **Why Funnel:** Claude's connectors are called from Anthropic's servers, not from your devices, so a tailnet-only address can't be reached. Funnel is Tailscale's way to publish one port of one machine. Only port 443 is published; PolyStrata, qwen serve and everything else stay tailnet-only.
- **Why port 443:** claude.ai only connects to connectors and their sign-in on the standard HTTPS port, 443. Anthropic said so in [claude-ai-mcp issue 1155](https://github.com/anthropics/claude-ai-mcp/issues/1155) (Oct 18, 2026). The first install used 8443: Funnel worked from the internet (`401` through it), but Claude's attempts never reached Minty and it showed "Couldn't reach". Port 443 on Minty had an old tailnet-only route to `127.0.0.1:7860` that nothing answered (see [Tailscale](tailscale.md)); the installer removes that route only when nothing listens on 7860.
- **Why a GitHub sign-in:** Claude's custom connectors sign in with OAuth. FastMCP's GitHub provider gives Claude the sign-in it expects (it registers itself, then sends you to GitHub) and asks GitHub who you are. The connector then checks your GitHub account's number, not its name, so a renamed or look-alike account can't get in.
- **Why read-only:** this is for getting information. Anything that changes files stays with a Claude Code session or the overnight agent.
- **Lock test mode:** while a file named `lock-test` exists in `~/.config/qwen-mcp`, every account is refused, yours included. `lock-test.sh` uses it so a real sign-in with your own account can prove the lock works.

## Set it up (once, after the merge)
1. **Get the change on Minty.** Why: the installer is in the repo.
   ```sh
   cd ~/Nix-forge && git pull
   ```
   Check: `ls minty/qwen-mcp` shows `install.sh`.
2. **Run the installer.** Why: it installs the program and its Python packages, runs the offline tests, and turns on Funnel for port 443 (asks your password once, through pkexec). On a Minty that had the first (8443) install, it also moves the address to 443, turns off Funnel on 8443 and removes the old 443 route to 7860.
   ```sh
   bash minty/qwen-mcp/install.sh
   ```
   Check: `OK` for the offline tests and Funnel, and it ends with `RESULT: installed, waiting for the GitHub app`. If Tailscale prints a link instead, open it, allow Funnel for Minty, and run the installer again.
3. **Make the GitHub OAuth App.** Why: it's the sign-in. On github.com: your picture → Settings → Developer settings → OAuth Apps → New OAuth App.
   - **Application name:** `Qwen connector (Minty)`
   - **Homepage URL:** `https://rileys-minty.taile9f484.ts.net`
   - **Application description:** `Sign-in for the Qwen connector on Minty, so Claude can use Qwen4, Qwen3.6 and read-only Qwen Code. Only Riley's account is let in.`
   - **Authorization callback URL:** `https://rileys-minty.taile9f484.ts.net/auth/callback`
   - Leave "Enable Device Flow" off. Press Register application.
4. **Save its ID and secret on Minty.** Why: the connector needs both. Run this first; it waits for you:
   ```sh
   bash ~/Nix-forge/minty/qwen-mcp/save-github-app.sh
   ```
   Then copy the Client ID from the GitHub page and paste it. Then press "Generate a new client secret" on GitHub, copy it, and paste it (it stays hidden). Check: `RESULT: saved, connector restarted`.
5. **Run the installer again.** Why: it checks the connector now answers and refuses calls without a sign-in.
   ```sh
   bash ~/Nix-forge/minty/qwen-mcp/install.sh
   ```
   Check: `OK   connector up, refuses calls without sign-in (401)` and `RESULT: installed. Add the connector in Claude with this URL: …/mcp`.
6. **Add it in Claude.** Why: this is what gives Claude the tools. In Claude's settings, Connectors → Add custom connector. Name `Qwen on Minty`, URL `https://rileys-minty.taile9f484.ts.net/mcp`, leave the advanced fields empty, Add. Then Connect: GitHub asks you to authorize "Qwen connector (Minty)"; say yes. Check: the connector shows connected, with three tools.

## Use it
Claude decides when to call it (your rule: when it needs information that isn't worth a Claude Code session). You can also ask directly, for example "ask Qwen4 on Minty …" or "have Qwen Code look through ~/Nix-forge for …".

- `ask_qwen(prompt, model="coding"|"prose", system, max_tokens)`: one answer, no files.
- `qwen_code(task, folder, max_minutes)`: Qwen Code reads the folder and answers. `folder` is relative to `~/Nix-forge` or an absolute path inside an allowed folder; anything outside is refused before Qwen Code starts.
- `minty_status()`: is PolyStrata up and how many models it lists, what's on the GPU, which folders are allowed.

## Start, stop, restart
```sh
systemctl --user restart qwen-mcp
```
```sh
systemctl --user stop qwen-mcp
```
**Take it off the internet** (the connector keeps running on loopback):
```sh
pkexec tailscale funnel --https=443 off
```
Turn it back on by running `install.sh` again.

## Health and logs
```sh
systemctl --user status qwen-mcp --no-pager
```
```sh
journalctl --user -u qwen-mcp -n 50 --no-pager
```
```sh
curl -s -o /dev/null -w '%{http_code}\n' -X POST https://rileys-minty.taile9f484.ts.net/mcp
```
Check: `401` (up, and refusing calls without a sign-in). Refused accounts show in the log as `refused GitHub account …`.

## Test the lock with a real sign-in
Why: proves that a GitHub account other than the allowed one can't get in, end to end through Claude.
1. On Minty:
   ```sh
   bash ~/Nix-forge/minty/qwen-mcp/lock-test.sh start
   ```
2. In Claude, disconnect the connector and connect it again, signing in with GitHub. Check: the tools fail or the connection is refused.
3. On Minty:
   ```sh
   bash ~/Nix-forge/minty/qwen-mcp/lock-test.sh end
   ```
   Check: `RESULT: lock test passed` and a `refused GitHub account … [lock test]` line. Then reconnect in Claude once more so it works again.

## Change its settings
Edit `~/.config/qwen-mcp/qwen-mcp.env`, then `systemctl --user restart qwen-mcp`.
- **More folders for Qwen Code:** `QWEN_MCP_WORKSPACES` takes folders separated by `:`. The first one is where a relative `folder` starts.
- **Model names:** `QWEN_MCP_CODING_MODEL`, `QWEN_MCP_PROSE_MODEL` (must match PolyStrata's names).
- **Port:** keep it on 443. Claude won't connect to 8443 or 10000, the other ports Funnel allows.

**New GitHub secret** (for example if it leaked): on the GitHub app's page, generate a new secret and delete the old one, then run `save-github-app.sh` again.

## Things to know
- **Public address.** Anyone on the internet can reach the sign-in page; only your GitHub account gets past it. If your GitHub account is taken over, so is this. Keep two-factor on GitHub.
- **Minty asleep = connector down.** Claude's calls fail until Minty wakes.
- **One model at a time.** PolyStrata loads one model at once, so a call can wait for a model swap, or for the overnight agent (2 to 8 AM).
- **Reads, doesn't change.** Qwen Code's plan mode forbids file changes and commands. The folder check stops it starting outside the allowed folders; what a running Qwen Code can read beyond the folder is limited by plan mode's read tools, not by a sandbox.
- **FastMCP is pinned** to 4.2.7 because the lock hooks into its sign-in code. An upgrade must pass the offline tests (`install.sh` runs them).

## Troubleshooting
| Symptom | Likely cause | Check | Fix |
|---|---|---|---|
| Claude can't connect | Minty asleep, service down, or Funnel off | `curl -X POST …/mcp` gives `401`? | Wake Minty; `systemctl --user restart qwen-mcp`; run `install.sh` |
| GitHub says the redirect URI isn't valid | Callback URL on the GitHub app is wrong | the app's settings | Set it to `https://rileys-minty.taile9f484.ts.net/auth/callback` |
| Signed in but every call fails | Lock test still on, or a different GitHub account | `ls ~/.config/qwen-mcp/lock-test`; log for `refused` | `lock-test.sh end`; sign in as riley1802 |
| Service won't start | Secrets missing or no allowed ids | `journalctl --user -u qwen-mcp -n 50` | `save-github-app.sh`; check `QWEN_MCP_ALLOWED_GITHUB_IDS` |
| `ask_qwen` errors | PolyStrata down or key missing | `minty_status`, `systemctl --user status polystrata` | Start PolyStrata |
| `qwen_code` says `qwen` not found | nvm's default Node changed | `nvm alias default` | Set it back, restart `qwen-mcp` |

## Remove it
```sh
pkexec tailscale funnel --https=443 off
```
```sh
systemctl --user disable --now qwen-mcp && rm ~/.config/systemd/user/qwen-mcp.service && systemctl --user daemon-reload
```
Then delete `~/.local/lib/qwen-mcp` and `~/.config/qwen-mcp`, remove the connector in Claude, and delete the OAuth App on GitHub.

## Tested
- **Offline, in the cloud (Dec 8):** 18 checks: the lock lets id 219228115 in, refuses another id using the name riley1802, a stranger, and a token GitHub rejects; lock test mode refuses even the allowed account and lets it back in afterwards; it won't start with no allowed ids; the three tools; the folder check refuses outside folders, `../` and `~/.config/polystrata`.
- **Sign-in plumbing, locally:** a call without sign-in gets `401` pointing at `/.well-known/oauth-protected-resource/mcp`; that names the `/mcp` URL; the sign-in metadata offers registration and PKCE; registration refuses a made-up callback and accepts Claude's.
- **Installer:** ran with fake `tailscale`, `pkexec` and `systemctl`: waits for the GitHub app, `save-github-app.sh` saves with mode 600, the second run reports `401` and `RESULT: installed`.
- **On Minty, Dec 8 (first install, port 8443):** installer ran clean (18 offline checks, Funnel on), GitHub app saved, connector up with `401` on Minty. From the internet: public DNS (Cloudflare and Google) gave only public Funnel addresses, and a POST through Funnel got `401` and showed in the log. Claude's "Add" and "Connect" failed with "Couldn't reach" and nothing from Anthropic reached the log: the 8443 problem above.
- **Move to 443, in the cloud:** installer ran with fake `tailscale`, `ss` and `pkexec` in Minty's Dec 8 state: moved the address to 443, turned off Funnel on 8443, removed the 443 route to 7860, turned on Funnel on 443, all in one password prompt; the sign-in metadata then names the URL without a port. A second run changes nothing; with something listening on 7860 it refuses and changes nothing.
- **Not yet run on Minty:** Funnel on 443, a real GitHub sign-in through Claude, the lock test with a real sign-in, Qwen Code's plan mode in a real call, a reboot.
