# Cassini mail sync (mbsync + goimapnotify)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/cassini-mail.nix` · **Last checked:** 2026-12-17

**Status:** OFF. The module is in the tree but `my.services.cassini-mail.enable` is `false`. Nothing runs. No mail accounts live in this repo.

Cassini job 7 step 2: pull IMAP into a local Maildir with **mbsync**, watch the mailbox with **goimapnotify** (IDLE), and run the same sync command on a **15-minute timer** when IDLE misses something. Mail sync only opens **outbound** IMAP. There is no tailnet address, no firewall port, and **no Homepage card** — Homepage is only for services you reach on Tailscale, and this one is not published there.

## At a glance
| | |
|---|---|
| Tailnet address | none (outbound IMAP only) |
| Units | `cassini-mail-idle.service`, `cassini-mail-sync.service`, `cassini-mail-sync.timer` |
| Config | `modules/services/cassini-mail.nix`, `hosts/nixos/default.nix` |
| Data | wherever the secret mbsync config says (not chosen in the module) |
| Secrets | `secrets/cassini-mail-mbsyncrc.age`, `secrets/cassini-mail-imapnotify.age` (not created yet) |

## How it's set up
Sources: `modules/services/cassini-mail.nix`, `secrets/secrets.nix`.

- System user `cassini-mail`, home `/var/lib/cassini-mail` — working directory only. **Maildir paths** are inside the encrypted mbsync file; Riley picks them when editing that secret (not `/var/lib`, `/data`, or `/vault` as the store root in the module).
- `cassini-mail-sync` in `/run/current-system/sw/bin` runs `mbsync -c <decrypted mbsyncrc> -a` for every channel in that file (no `-V`; the script does not print the config).
- **IDLE:** `cassini-mail-idle.service` runs `goimapnotify` with the decrypted YAML. On new mail it runs the same sync script.
- **Timer:** `cassini-mail-sync.timer` fires every 15 minutes (`*:0/15`), same pattern as the PIA port-forward timer in `modules/network/pia.nix`.
- Two agenix files, mode `0440`, root:`cassini-mail`. This module does not install an OAuth token helper for Outlook.

## Add the secrets
From the repo root, **after** this change is merged (the public-key rules are in `secrets/secrets.nix`):

```sh
agenix -e secrets/cassini-mail-mbsyncrc.age
```

```sh
agenix -e secrets/cassini-mail-imapnotify.age
```

Then set `my.services.cassini-mail.enable = true` in `hosts/nixos/default.nix` in a follow-up deploy. Do not paste the filled-in files into chat.

### What each secret holds
1. **`cassini-mail-mbsyncrc.age`** — a full **mbsync** config (every account). Passwords or `PassCmd` only inside this encrypted file.
2. **`cassini-mail-imapnotify.age`** — **goimapnotify** YAML, one watcher per account. Every `onNewMail` must be exactly `/run/current-system/sw/bin/cassini-mail-sync` (syncs all channels; no account name on the command).

Never commit the plaintext secrets. Replace host and username in the samples below with yours.

The Maildir path is yours to pick when you write the secret. This module does not choose one. On Dec 17 the disks had about 552 GB free on `/`, 215 GB free on `/data`, and 582 GB free on `/vault`. All mail ever may be large, and nothing has been synced, so the size is unknown. `/data` is your home disk: do not add Nix tmpfiles under it. `/vault`'s parent directory has to stay `root:root`.

### Sample mbsync shape (not real)
```ini
IMAPAccount example
Host imap.example.invalid
User not-a-real-account
PassCmd "read-password-from-somewhere"
SSLType IMAPS
AuthMechs *
CertificatePath /etc/ssl/certs/ca-certificates.crt

IMAPStore example-remote
Account example

MaildirStore example-local
Path /path/you/choose/example/
Inbox /path/you/choose/example/INBOX
SubFolders Verbatim

Channel example
Far :example-remote:
Near :example-local:
Create Both
Sync All
```

### Sample goimapnotify shape (not real)
goimapnotify 2.5.5 reads a `configurations` list. For port 993 set `tls: true` and `starttls: false`. The first start runs `onNewMail` once, then waits on IDLE.
```yaml
configurations:
  - host: imap.example.invalid
    port: 993
    tls: true
    starttls: false
    username: not-a-real-account
    passwordCMD: "read-password-from-somewhere"
    xoAuth2: false
    boxes:
      - mailbox: INBOX
        onNewMail: /run/current-system/sw/bin/cassini-mail-sync
```

## Sign-in facts (providers' docs, Dec 17 2026)
These are not a choice in the module — they describe what the providers require when you fill the secrets.

- **Gmail:** a normal account password does not work for IMAP. Google documents OAuth, or an [app password](https://support.google.com/accounts/answer/185833) when 2-Step Verification is on. Workspace accounts cannot always create an app password.
- **Outlook.com / Hotmail / Live:** IMAP host `outlook.office365.com`, port 993, SSL; username is the mailbox address. Authentication is **OAuth2 only** — basic auth ended 16 Sep 2024. **mbsync** can use XOAUTH2 when the config has `AuthMechs XOAUTH2` and `PassCmd` prints a token. **goimapnotify** can do the same with `xoAuth2: true` and `passwordCMD` printing the token (its own docs). **This module does not install a token helper.**

## Start, stop, restart
These ask for your password (`pkexec`).
```sh
pkexec systemctl restart cassini-mail-idle.service
```
```sh
pkexec systemctl restart cassini-mail-sync.timer
```

Check:
```sh
systemctl is-active cassini-mail-idle.service
```
```sh
systemctl list-timers cassini-mail-sync.timer --no-pager
```

## Turn it on or off for good
The line is in `hosts/nixos/default.nix`: `my.services.cassini-mail.enable = true;` (false today).

The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md).

## Not tested here
No secret files exist yet on this branch, so there has been no live sync, no message counts, no disk-use check, and no IDLE test.