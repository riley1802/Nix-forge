# Cassini mail sync (mbsync + goimapnotify)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/cassini-mail.nix` · **Last checked:** 2026-12-17

**Status:** OFF. The module is in the tree but `my.services.cassini-mail.enable` is `false`. Nothing runs until Riley adds the three secrets and the Outlook sign-in (below). No mail accounts live in this repo.

Cassini job 7 step 2: pull IMAP into a local Maildir with **mbsync**, watch the mailbox with **goimapnotify** (IDLE), and run the same sync command on a **15-minute timer** when IDLE misses something. Mail sync only opens **outbound** IMAP. There is no tailnet address, no firewall port, and **no Homepage card** — Homepage is only for services you reach on Tailscale, and this one is not published there.

## At a glance
| | |
|---|---|
| Tailnet address | none (outbound IMAP only) |
| Units | `cassini-mail-idle.service`, `cassini-mail-sync.service`, `cassini-mail-sync.timer` |
| Config | `modules/services/cassini-mail.nix`, `hosts/nixos/default.nix` |
| Data | Maildir under `/data/mail` (the disk Cassini's data lives on); sign-in state in `/var/lib/cassini-mail` |
| Secrets | `secrets/cassini-mail-mbsyncrc.age`, `secrets/cassini-mail-imapnotify.age`, `secrets/cassini-mail-oama.age` (none created yet) |

## How it's set up
Sources: `modules/services/cassini-mail.nix`, `secrets/secrets.nix`.

- System user `cassini-mail`, home `/var/lib/cassini-mail` (working directory, oama's config link and token store, a small GnuPG home). The Maildir lives under `/data/mail`, a folder the module creates (`0750 cassini-mail:cassini-mail`) at boot. The units wait for `/data` to be mounted. The mbsync secret should point its `Path` lines inside `/data/mail/<account>/`.
- `cassini-mail-sync` in `/run/current-system/sw/bin` runs `mbsync -c <decrypted mbsyncrc> -a` for every channel in that file (no `-V`; the script does not print the config).
- **IDLE:** `cassini-mail-idle.service` runs `goimapnotify` with the decrypted YAML. On new mail it runs the same sync script.
- **Timer:** `cassini-mail-sync.timer` fires every 15 minutes (`*:0/15`), same pattern as the PIA port-forward timer in `modules/network/pia.nix`.
- Three agenix files, mode `0440`, root:`cassini-mail`.
- **Outlook sign-in:** `oama` (from nixpkgs) gets and refreshes the OAuth2 access token. `mbsync` is nixpkgs `isync` built with `withCyrusSaslXoauth2 = true`, so it can send that token (`AuthMechs XOAUTH2`). `cassini-mail-sync` and `cassini-mail-idle` have `oama` and `gpg` on their PATH, plus `XDG_CONFIG_HOME`, `XDG_STATE_HOME` and `GNUPGHOME` under `/var/lib/cassini-mail`, so the secrets can say `PassCmd "oama access you@example"` and `passwordCMD: "oama access you@example"`. oama's `config.yaml` is the third secret, linked into place by tmpfiles.

## Add the secrets
From the repo root, **after** this change is merged (the public-key rules are in `secrets/secrets.nix`):

```sh
agenix -e secrets/cassini-mail-mbsyncrc.age
```

```sh
agenix -e secrets/cassini-mail-imapnotify.age
```

```sh
agenix -e secrets/cassini-mail-oama.age
```

Then set `my.services.cassini-mail.enable = true` in `hosts/nixos/default.nix` in a follow-up deploy. Do not paste the filled-in files into chat.

### What each secret holds
1. **`cassini-mail-mbsyncrc.age`** — a full **mbsync** config (every account). Passwords or `PassCmd` only inside this encrypted file.
2. **`cassini-mail-imapnotify.age`** — **goimapnotify** YAML, one watcher per account. Every `onNewMail` must be exactly `/run/current-system/sw/bin/cassini-mail-sync` (syncs all channels; no account name on the command).

3. **`cassini-mail-oama.age`** — oama's `config.yaml`: the Microsoft app's `client_id` under `services: microsoft:`, and the encryption block `encryption: {tag: GPG, contents: <key id>}` (a headless service user has no keyring). Device-code sign-in needs no client secret.

Never commit the plaintext secrets. Replace host and username in the samples below with yours.

The Maildir goes under `/data/mail` (215 GB free on `/data` on Dec 17; nothing has been synced, so the size is unknown). The module only creates `/data/mail` itself; each account's folder is created by mbsync (`Create Near`). The backup leaves the mail copy out (see the Cassini `/data` layout guide, once that is merged): the mail stays on the provider.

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
Path /data/mail/example/
Inbox /data/mail/example/INBOX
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
- **Outlook.com / Hotmail / Live:** IMAP host `outlook.office365.com`, port 993, SSL; username is the mailbox address. Authentication is **OAuth2 only** — basic auth ended 16 Sep 2024. **mbsync** uses XOAUTH2 when the config has `AuthMechs XOAUTH2` and `PassCmd "oama access <address>"`. **goimapnotify** does the same with `xoAuth2: true` and `passwordCMD: "oama access <address>"`. oama and the XOAUTH2-capable mbsync come from this module.

### Outlook sign-in, by hand (not tested)
Nothing below has been run: no Microsoft app, token or mailbox exists yet. Riley does these once, after the three secrets exist and `enable = true` has deployed. They are the steps oama's own docs describe, adapted to a service user.

1. A Microsoft app registration whose `client_id` goes in `cassini-mail-oama.age` (oama's device-code flow for the `microsoft` service). I have not checked which app type or consent a personal Outlook.com account needs.
2. A GnuPG key with no passphrase for the service user, in `/var/lib/cassini-mail/gnupg`, whose id goes in the `encryption` block of that file.
3. Run oama once as the service user to sign in, for example `pkexec --user cassini-mail env XDG_CONFIG_HOME=/var/lib/cassini-mail/config XDG_STATE_HOME=/var/lib/cassini-mail/state GNUPGHOME=/var/lib/cassini-mail/gnupg oama authorize microsoft <address>`, and follow the code it prints. The refresh token is then kept GPG-encrypted in `/var/lib/cassini-mail/state/oama`.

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
No secret files exist yet on this branch, so there has been no live sync, no message counts, no disk-use check, no IDLE test, and no Outlook sign-in. The module was checked by building the system with the service enabled against empty stand-in secret files (not committed); that proves the units and tmpfiles rules evaluate, nothing more.