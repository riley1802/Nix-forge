# Qwen Code from the phone (qwen serve)

**Device:** Minty · **Hand-made, files in `minty/qwen-serve/`** · **Last checked:** 2026-12-08

`qwen serve` runs Qwen Code on Minty as an always-on daemon with its own web page (the Web Shell). You open that page on the Fold, over Tailscale, and talk to the same Qwen Code you use in Minty's terminal: same `~/.qwen/settings.json` (PolyStrata, Qwen4 by default), same `QWEN.md` rules and skills. Chats are saved, so a conversation is still there when you come back, from the phone or after a restart.

## At a glance
| | |
|---|---|
| Address | https://rileys-minty.taile9f484.ts.net:4170 (tailnet only) |
| Phone link | `~/.config/qwen-serve/phone-link`: the address plus `#token=…`. Opening it signs you in; without it the page asks for the token. Shown as QR codes by `minty/qwen-serve/phone-qr.sh` |
| Listens on | Minty's Tailscale address (`tailscale ip -4`, 100.117.150.108 on Dec 8), port 4170. Not on the home network, not on loopback |
| HTTPS | Tailscale's own certificate (Let's Encrypt) for `rileys-minty.taile9f484.ts.net`, copied to `/var/lib/qwen-serve-cert/` |
| Token | `~/.config/qwen-serve/token` (mode 600, 64 hex characters). Every API call needs it |
| Workspace | your whole home folder (your pick). Qwen Code can read and change anything in it |
| Approval mode | **Auto** (your pick): Qwen Code's model checks each risky command itself and blocks destructive ones; other steps go ahead. Set as `tools.approvalMode` in `~/.qwen/settings.json`, so terminal Qwen Code uses it too (old file kept as `settings.json.bak`) |
| Model | whatever `~/.qwen/settings.json` says (Qwen4 on PolyStrata by default). The PolyStrata key is read from `~/.config/polystrata/api-key` |
| Chats | saved (chat recording on); a chat isn't dropped while the phone is away (`--session-idle-timeout-ms 0`) |
| Units | `qwen-serve.service` (user: use `systemctl --user`), `qwen-serve-cert.timer` and `.service` (system, daily) |
| Settings | `~/.config/qwen-serve/qwen-serve.env` (host, port, workspace) |
| Program | `~/.local/lib/qwen-serve/qwen-serve.sh` (user), `/usr/local/lib/qwen-serve/qwen-serve-cert.sh` (root) |
| Homepage | AI group, card "Qwen Code (phone)". The card's link has no token, so use your phone link |

## How it's set up
```mermaid
flowchart LR
  F[Fold, Chrome] -- tailnet, HTTPS, token in link --> Q[qwen serve on Minty :4170]
  Q --> C[Qwen Code, workspace = home folder]
  C --> P[PolyStrata :8090, Qwen4]
  T[qwen-serve-cert.timer, daily, root] -- tailscale cert --> K[/var/lib/qwen-serve-cert/]
  K --> Q
```

- **Why not Tailscale Serve like PolyStrata:** qwen serve guards its loopback address against DNS rebinding: a request whose `Host` isn't `127.0.0.1:4170` (or `localhost:4170`) gets `403 Invalid Host header`, and `--allow-origin` can't change that (Qwen Code docs, `docs/users/qwen-serve.md`, v0.29.0). Tailscale Serve passes the browser's `Host` through unchanged (Tailscale source, `ipn/ipnlocal/serve.go`: `r.Out.Host = r.In.Host`). So qwen serve listens on the Tailscale address itself.
- **Token:** on any address other than loopback, qwen serve requires the token on every API call. The page's static files load without it; the page then reads the token from the `#token=` part of the link, removes it from the address bar, and keeps it in that tab. The `#…` part never leaves the phone in a request.
- **`--allow-origin https://rileys-minty.taile9f484.ts.net:4170`:** the page's terminal and voice parts use WebSockets, which have their own origin check.
- **Certificate:** `qwen-serve-cert.sh` runs `tailscale cert` as root once a day, copies the certificate (644) and key (640, your group) to `/var/lib/qwen-serve-cert/`, and restarts `qwen-serve` when the certificate changed. Tailscale caches the certificate and renews it before it runs out (Let's Encrypt certificates last 90 days). A renewal restart drops the open connection; reload the page and open the chat again.
- **Start order:** `qwen-serve.sh` loads nvm's default Node (where Qwen Code lives), reads the token and PolyStrata key, waits up to 2 minutes for a Tailscale address, then starts `qwen serve`. Lingering (already on for the overnight agent) keeps it running without a login.

Command it runs (from `qwen-serve.sh`):
```sh
qwen serve --hostname <tailscale IP> --port 4170 --workspace "$HOME" \
  --tls-cert /var/lib/qwen-serve-cert/rileys-minty.taile9f484.ts.net.crt \
  --tls-key /var/lib/qwen-serve-cert/rileys-minty.taile9f484.ts.net.key \
  --allow-origin https://rileys-minty.taile9f484.ts.net:4170 \
  --session-idle-timeout-ms 0 --chat-recording --no-token-qr
```

## Set it up (once, after the merge)
1. **Get the change on Minty.** Why: the installer is in the repo. On Minty:
   ```sh
   cd ~/Nix-forge && git pull
   ```
   Check: `ls minty/qwen-serve` shows `install.sh`. (If your clone is somewhere else, `cd` there.)
2. **Install qrencode.** Why: it draws the QR codes the Fold scans. Once only:
   ```sh
   pkexec apt install qrencode
   ```
   Check: `command -v qrencode` prints a path.
3. **Run the installer.** Why: it installs the service, sets Auto approval mode, makes the token, gets the certificate (asks your password once, through pkexec), starts it, checks it and prints the QR codes.
   ```sh
   bash minty/qwen-serve/install.sh
   ```
   Check: it ends with `RESULT: installed.` and shows `OK` for the page, `/health` with the token, the refusal without the token, and `QR codes printed`.
4. **Scan code 1 with the Fold.** Why: code 1 is the phone link, which carries the token. Point the Fold's camera at it, open it in Chrome. Check: the chat opens with no token box (tested Dec 8).
5. **Bookmark it.** Why: the bookmark is how you get back in after closing the tab. In Chrome, tap ⋮ (three dots, top right), then the star. Check: close the tab, open the bookmark from ⋮ → Bookmarks, and the chat opens (tested Dec 8).
6. **Optional backup: save the token in Chrome (untested).** Why: a second way in if a bookmark ever asks for the token. Close the tab, open https://rileys-minty.taile9f484.ts.net:4170 in Chrome, and it asks for the token. Scan code 2, copy the text, paste it in the box. If Chrome offers to save it as a password, say yes; next time it fills in by itself and you don't need Minty.

Already installed? Skip step 3: `git pull`, install qrencode, then show the codes with:
```sh
bash minty/qwen-serve/phone-qr.sh
```

### How long the link lasts
- **On Minty:** forever. The token only changes if you delete `~/.config/qwen-serve/token` (see "New token"). Reboots, restarts, certificate renewals and re-running the installer all keep it, so the QR codes stay good.
- **On the Fold:** until you close the tab. The page takes the token out of the address bar and keeps it only in that tab (Qwen Code 0.29.6's Web Shell code; checked Dec 8). A reload keeps it; closing the tab loses it, and the page asks for the token again.
- **Not the home screen.** "Add to home screen" installs an app that always opens the bare address, so it asks for the token on every launch.
- **Use a bookmark (tested Dec 8):** bookmark the page right after opening it from code 1 (⋮ → star). Closing the tab and opening the bookmark opens the chat signed in. Why the bookmark keeps the token wasn't checked; if a bookmark ever asks for the token, scan code 1 and bookmark again.

## Use it
- **From the Fold:** open your Chrome bookmark, start or reopen a chat, type what you want done. Qwen Code works in your home folder on Minty, so name the folder ("in ~/Nix-forge, …").
- **Permission prompts:** in Auto mode most steps go ahead; when Qwen Code still asks, the question shows on the page and waits for you (no time limit).
- **After a restart or a certificate renewal:** reload the page; saved chats can be opened again.
- **On Minty itself:** the same address works in Minty's browser (it's on the tailnet too), with the same link.

## Start, stop, restart
```sh
systemctl --user restart qwen-serve
```
```sh
systemctl --user stop qwen-serve
```
```sh
systemctl --user disable --now qwen-serve
```
The last one also keeps it off after reboots; `systemctl --user enable --now qwen-serve` turns it back on.

## Health and logs
```sh
systemctl --user status qwen-serve --no-pager
```
```sh
journalctl --user -u qwen-serve -n 50 --no-pager
```
```sh
curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer $(cat ~/.config/qwen-serve/token)" https://rileys-minty.taile9f484.ts.net:4170/health
```
Check: `200`. Certificate:
```sh
systemctl list-timers qwen-serve-cert.timer --no-pager
```
```sh
journalctl -u qwen-serve-cert -n 20 --no-pager
```
The last line of a run shows `notAfter=…`, the expiry date.

## Change its settings
Edit `~/.config/qwen-serve/qwen-serve.env` (host, port, workspace), then `systemctl --user restart qwen-serve`. If you change the port, the Homepage card in `modules/services/homepage.nix` and your phone link need the new port too.

**New token** (for example if the link leaked):
```sh
rm ~/.config/qwen-serve/token && bash ~/Nix-forge/minty/qwen-serve/install.sh
```
Check: new QR codes print. The Fold's saved token and any bookmark now get `401`, so scan the new codes and save the new token.

## Things to know
- **Minty asleep = page down.** Nothing here keeps Minty awake (your pick, Dec 8: leave sleep alone), and the Fold can't wake it. The overnight agent's 2 AM timer can wake it, and puts it back to sleep afterwards if it woke it.
- **One model at a time.** PolyStrata loads one model at once. If you chat from the phone while the overnight agent runs (2 to 8 AM), requests take turns and may swap models (about 7 to 14 s a swap), and the overnight agent uses Qwen4 256K.
- **Whole home folder.** Qwen Code can read and change anything under `/home/riley`, including keys and configs. It can't use pkexec without your password.
- **Experimental.** `qwen serve` is marked "Stage 1 experimental" in Qwen Code 0.29.6's help.

## Troubleshooting
| Symptom | Likely cause | Check | Fix |
|---|---|---|---|
| Page won't load on the Fold | Minty asleep, Tailscale off on the phone, or service down | `systemctl --user status qwen-serve` on Minty; Tailscale app on the phone | Wake Minty; turn Tailscale on; `systemctl --user restart qwen-serve` |
| Page asks for the token, or `401` errors | The tab was closed, or opened without the `#token=` part | the address you opened | Open your bookmark; if that asks too, scan code 1 again (`bash minty/qwen-serve/phone-qr.sh` on Minty) and bookmark again |
| Service keeps restarting | No certificate, no Tailscale address, or `qwen` not found | `journalctl --user -u qwen-serve -n 50` | `pkexec systemctl start qwen-serve-cert.service`; `tailscale ip -4`; `nvm alias default` |
| Certificate expired in the browser | Renewal failed | `journalctl -u qwen-serve-cert -n 20` | `pkexec systemctl start qwen-serve-cert.service` |
| Answers very slow | Model loading or swapping, or the overnight agent is using PolyStrata | `curl -s http://127.0.0.1:8090/status` | Wait |
| `403` on the page's terminal or voice | Address in the browser differs from `--allow-origin` | the address bar | Use exactly https://rileys-minty.taile9f484.ts.net:4170 |

## Remove it
```sh
systemctl --user disable --now qwen-serve && rm ~/.config/systemd/user/qwen-serve.service && systemctl --user daemon-reload
```
```sh
pkexec bash -c 'systemctl disable --now qwen-serve-cert.timer; rm -f /etc/systemd/system/qwen-serve-cert.{service,timer}; rm -rf /usr/local/lib/qwen-serve /var/lib/qwen-serve-cert; systemctl daemon-reload'
```
Then delete `~/.local/lib/qwen-serve` and `~/.config/qwen-serve`, and any saved token or bookmark on the Fold. Saved chats stay in Qwen Code's own folders.

## Tested
- **Not run on Minty** (this was written from the cloud). Checked: the flags against your `qwen serve --help` from Qwen Code 0.29.6 on Minty (Dec 8); the docs for auth, `#token=` links, origins and saved chats (v0.29.0 docs); Tailscale's Serve source for why Serve can't be used.
- **Stub test:** `install.sh` and `qwen-serve.sh` ran with fake `pkexec`, `systemctl`, `curl`, `tailscale`, and `qwen`: files and modes (token and link 600), the filled-in certificate unit, the check lines, and the exact `qwen serve` command above. shellcheck clean.
- **Approval-mode edit:** tested on a sample settings file (only `tools.approvalMode` changes) and on a file with comments (left as it was, `MISS` line).
- **Run on Minty Dec 8 (first install):** certificate fetched, timer enabled, page `200`, `/health` with the token `200`, refused without the token (`401`). KDE Connect couldn't reach the Fold, so the link moved to QR codes.
- **QR codes, Dec 8 on Minty and the Fold:** `phone-qr.sh` printed both codes with the real `qrencode` 4.1.1. Scanning code 1 opened the chat signed in, with no token box. Bookmarked with the star, closed the tab, opened the bookmark: the chat opened. Earlier, `phone-qr.sh` also ran with a fake `qrencode` for the `MISS` lines.
- **Still untested:** Chrome saving the token as a password (step 6), the page from outside home Wi-Fi, Auto mode in phone chats (Qwen Code's docs say some modes need a trusted folder), renewal restarts, a reboot.
