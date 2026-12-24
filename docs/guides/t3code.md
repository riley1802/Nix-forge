# T3 Code

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/agents/t3code.nix` · **Last checked:** 2026-12-23 (before the deploy; see [Tested](#tested))

T3 Code is a control plane for coding agents: you start threads, watch them work, approve or deny what they want to run, read the diffs, and open a terminal, from the desktop, a browser or the T3 Code phone app. It runs on this desktop, and the agent behind it is OpenCode, pointed at **Qwen4 on [PolyStrata](polystrata.md)** (Minty). Everything stays on your tailnet: nothing is public, and T3's own cloud relay (T3 Connect) is never signed in.

## At a glance
| | |
|---|---|
| Address | https://nixos.taile9f484.ts.net:3773 (tailnet only, signed in by pairing) |
| Local port | 127.0.0.1:3773 |
| Unit | `t3code.service` (a **user** unit: use `systemctl --user`; lingering is on, so it starts at boot) |
| Config | `modules/agents/t3code.nix`, `modules/system/overlays.nix` (the unstable packages), `hosts/nixos/default.nix` |
| Packages | `pkgs.t3code` 0.1.2 (`t3`, `t3code-desktop`) and `pkgs.opencode` 2.1.4, both from the unstable pin. nixos-26.05 has t3code 0.0.24 and opencode 1.15.10. T3 Code needs OpenCode 2.0.18 or newer for full support |
| Data | `~/.t3-service/` (threads, settings, logs, attachments). Not `~/.t3`: the desktop app keeps its own server there |
| T3 settings | `~/.t3-service/userdata/settings.json`. Written once on the first start, then the app owns it |
| OpenCode config | a store file (`OPENCODE_CONFIG`), no secret in it. Shows as `/nix/store/…-t3code-opencode.json` in `systemctl --user show t3code -p Environment` |
| Key | `/run/agenix/t3code-polystrata-key`, decrypted from `secrets/cassini-hub-polystrata.age` (the removed Cassini hub's PolyStrata key; PolyStrata still accepts it). Never printed, never in git |
| Model | `polystrata/qwen4-35b-a3b-ista-iq3xxs-q8t` (default), also Qwen3.6 (prose) and Flint |
| Pairing command | `t3code-pair` |
| Homepage | a "T3 Code" card in the AI group |

## How it's set up
- **One server, one address.** `t3 serve` listens on `127.0.0.1:3773`. The one Tailscale Serve unit (`modules/network/tailscale.nix`) publishes HTTPS on 3773 of the tailnet name, like SearXNG. T3's own `--tailscale-serve` flag is not used: a second writer of Serve config races the hub and drops routes at boot. `t3code-pair` runs `t3 pair --tailscale --tailscale-serve-port 3773`, which sees the hub's route already points at this server and changes no Tailscale setting.
- **Qwen4 through OpenCode.** T3 Code starts OpenCode as its agent. OpenCode's config limits it to the `polystrata` provider (`enabled_providers`), uses the same models and context limits as Minty's `opencode.json` ([opencode](opencode.md)), and reads the key from the agenix file with `{file:…}`. A terminal `opencode` on the desktop uses the same config.
- **Why only PolyStrata.** When T3's chosen text generator can't run, it falls back to another enabled provider. For OpenCode that fallback model is `opencode/big-pickle`, which runs on OpenCode's public service, and your first message would go there. Limiting OpenCode to PolyStrata removes it.
- **Permissions.** New threads start in **Auto-accept edits** (your pick). T3's own default is Full access. See [Permission modes](#permission-modes).
- **Telemetry Off.** `T3CODE_TELEMETRY_TIER=off` is set on the service; it outranks the saved setting and locks it. T3's default is Minimal (usage events with hashed IDs to `ingest.t3.codes`).
- **Provider update checks off** (`enableProviderUpdateChecks` and `autoUpdateProviders` are false in the seeded settings). Nix owns the versions. T3's default for the checks is on.
- **No pairing token in the journal.** `t3 serve` prints a one-time pairing link and QR code to stdout. The desktop's journal is served on the tailnet with no sign-in ([journal gateway](journal-gateway-desktop.md)), so the unit sends stdout to nowhere. T3's own logs are in `~/.t3-service/userdata/logs/`.
- **Seeded settings** (first start only): `defaultRuntimeMode` auto-accept-edits, OpenCode enabled, default model Qwen4, update checks off. To get them back, stop the unit, delete `~/.t3-service/userdata/settings.json`, start it.

## Permission modes
Per thread, from the composer (`mod+shift+a`) or the model picker's **Permissions** menu. The default for new threads is in **Settings → Threads → New threads → Permissions**.

| Mode | What it does with OpenCode and Qwen4 |
|---|---|
| **Supervised** | Every shell command and every file change waits for you (Allow once, Allow for workspace, Deny), on the desktop or the phone |
| **Auto-accept edits** (the default here) | File edits go through; shell commands and other actions still ask |
| **Auto** | Uses the provider's own reviewer. OpenCode has none, so this behaves like Supervised |
| **Full access** | No prompts at all: commands, edits, git push, deleting files, anything your user can reach on this desktop |

"Allow for workspace" applies to every OpenCode session in that workspace. Use "Allow once" when unsure. Reading `.env` files asks even in Auto-accept edits.

## Does it call Qwen4 in the background?
Checked in T3 Code's source (0.1.x) and OpenCode's docs on Dec 23, 2026, plus a throwaway server run with the same config and no key: it made no connection to Minty.

| What | Calls Qwen4? |
|---|---|
| Starting T3 Code, checking providers | No. OpenCode lists the models from its config; nothing is sent to PolyStrata |
| Thread title (after your first message in a thread) | Not through Qwen4 by default. T3's default text generator is Codex, which isn't set up here. If Claude is signed in on this account, the title comes from Claude (Haiku). Otherwise it fails quietly and the thread keeps its placeholder title |
| Branch names, commit messages, PR text | Same as the title, and only when you press the button for it |
| Transcript cleanup (voice) | Off by default. If turned on, it uses the same text generator |
| OpenCode's own session title | Probably: OpenCode normally writes a session title with one small request to its `small_model`, which is set to Qwen4 here so PolyStrata never swaps models for it. Not confirmed on 2.1.4 (no model was called in the pre-deploy checks); it would happen only when you send a message |
| Background compaction | No. Off in OpenCode's config (`compaction.background` false) and in T3 (Labs, off) |
| Idle | Nothing. No timer sends anything to PolyStrata |

So Qwen4 is called only when you (or an agent you started) send something. To make titles and commit text come from Qwen4 instead, set **Settings → Threads → Text generation model** to Qwen4. That adds one request per new thread and per commit message, still only when you act.

## Hook it up
1. **Check the server is up.** Why: everything else needs it.
   ```sh
   systemctl --user is-active t3code
   curl -s http://127.0.0.1:3773/.well-known/t3/environment | head -c 120
   ```
   Check: `active`, then JSON starting `{"environmentId"`. If it says `inactive` after a deploy, start it: `systemctl --user start t3code`.
2. **Pair the desktop browser.** Why: the web app is how you sign in the first time and how you set up the project.
   ```sh
   t3code-pair
   ```
   Check: it prints a link like `https://nixos.taile9f484.ts.net:3773/pair#token=…` and a QR code. The link works once and expires after 5 minutes. Open it in Chrome on this desktop.
3. **Turn OpenCode on and look at the models.** In the web app: **Settings → Providers**. OpenCode should be on and list Qwen4 (coding), Qwen3.6 (prose) and Flint.
4. **Add a project** (a folder under `~`) and start a thread. Check: the model picker says Qwen4 and the permissions menu says Auto-accept edits.
5. **Pair your phone.** Install T3 Code from the App Store or Google Play, run `t3code-pair` again, and scan the QR code in the app or open the link on the phone. The phone must be on the tailnet.

The mobile app also offers T3 Connect. Don't sign in to it: it is T3's cloud relay, and this setup is tailnet only.

## Voice
- **Dictation on the phone** is the default: the phone transcribes on the device (iOS 26 or newer; Android 12 or newer with Google speech services), so no audio leaves the phone and nothing is sent to Minty. Press the microphone in the composer, speak, review the text, send.
- **Dictation on the desktop** downloads a speech model once on first use (a download from the internet), then transcribes on this desktop. Settings are in **Settings → Voice → Advanced → Recognition**. Skip it if you only dictate on the phone.
- **Raw audio** (sending the recording itself) stays off: Qwen4 takes no audio.
- **Read aloud** is on the phone side (the phone speaks the reply).
- This is dictation and read-aloud, not a hands-free conversation.

## Start, stop, restart
User unit, no password:
```sh
systemctl --user restart t3code
systemctl --user stop t3code
systemctl --user start t3code
```
Check: `systemctl --user is-active t3code` says `active`, and the curl in step 1 answers.

## Health and logs
```sh
systemctl --user status t3code --no-pager
tail -n 50 ~/.t3-service/userdata/logs/server.trace.ndjson
curl -s http://127.0.0.1:3773/.well-known/t3/environment | head -c 120
ss -ltn 'sport = :3773'
tailscale serve status | grep 3773
```
`journalctl --user -u t3code` only shows start and stop lines on purpose. OpenCode's log is `~/.local/share/opencode/log/`. For the model side see PolyStrata's own log on Minty (`journalctl --user -u polystrata -n 30`).

## Troubleshooting
| Symptom | Likely cause | Check | Fix |
|---|---|---|---|
| Page won't load on the phone | Phone off the tailnet, or the Serve route missing | `tailscale serve status \| grep 3773` on the desktop | Join the tailnet; `pkexec systemctl restart tailscale-serve` |
| Pairing link says expired | Links last 5 minutes and work once | none | Run `t3code-pair` again |
| OpenCode shows no models | Config not loaded, or provider off | **Settings → Providers → Refresh provider status** | Turn OpenCode on; `systemctl --user restart t3code` |
| 401 from PolyStrata in a thread | Key file missing or changed on Minty | `ls -l /run/agenix/t3code-polystrata-key` | Run `nixctl apply`; if Minty's key changed, tell Claude (the `.age` file is Riley's to re-encrypt) |
| First reply takes 15 to 50 s | PolyStrata loads Qwen4 and reads OpenCode's big prompt | `curl -s https://rileys-minty.taile9f484.ts.net:8090/health` | Normal after an idle unload (Qwen4 unloads after 2 minutes) |
| A game is running on Minty | The GPU is busy | `nvidia-smi` on Minty | Don't send messages until it's over |
| Threads vanished | Used `~/.t3` (desktop app) instead of the service | open the tailnet address, not `t3code-desktop` | Use the web app at the address above |
| OpenCode asks to convert a database | An old `~/.local/share/opencode/opencode.db` from October | first start of OpenCode 2 | Let it convert, or move that folder aside first |

## Undo / remove it
- **Turn it off:** `nixctl disable agents/t3code`, then `nixctl apply "turn off T3 Code"`. The Serve route is turned off with it. Files stay in `~/.t3-service`.
- **Forget the phone:** **Settings → Sharing & access** in the web app, revoke the device. Or `t3 auth session list --base-dir ~/.t3-service`, then `t3 auth session revoke <id> --base-dir ~/.t3-service`.
- **Back to the old state:** revert the PR on `staging`.

## Tested
Before the deploy, on this desktop, Dec 23, 2026: the config evaluates and `nixfmt`, `statix` and `deadnix` pass; `t3code` 0.1.2 and `opencode` 2.1.4 build from the unstable pin; a throwaway T3 server (temporary folders, loopback port, same settings and OpenCode config, a dummy key) started, kept the seeded `settings.json`, reported OpenCode "ready" with the two models listed, and made no connection to Minty; `opencode models` with the planned config lists only `polystrata/…` models; the unused `cassini-hub-polystrata.age` key decrypts with your key and PolyStrata answered `/v1/models` with HTTP 200 (no key gives 401). No model was called. Not yet tested: the deployed service, the Serve route, a Qwen4 thread, pairing, the phone, voice.
