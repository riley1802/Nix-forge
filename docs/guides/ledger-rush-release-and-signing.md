# Ledger Rush release and signing

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/ledger-rush-release/ledger-rush-release.nix`, `modules/services/ledger-rush-signing-key/ledger-rush-signing-key.nix` · **Last checked:** 2026-12-06

Two modules that keep the Ledger Rush game's signing key on this desktop and sign its releases here. GitHub builds the game unsigned; a GitHub runner on this desktop signs the APK with the Ledger Rush key, checks it, and publishes the GitHub Release, so the key never leaves this machine.

## At a glance
| | |
|---|---|
| Address | none (background jobs) |
| Local port | none |
| Unit | `ledger-rush-signing-key-check.service` (key check), `github-runner-ledger-rush.service` (the runner), `github-runner-ledger-rush-token.path` (starts the runner when the token appears) |
| Config | `modules/services/ledger-rush-signing-key/ledger-rush-signing-key.nix`, `modules/services/ledger-rush-signing-key/cert.pem` (public certificate), `modules/services/ledger-rush-release/ledger-rush-release.nix`, `hosts/nixos/default.nix` |
| Data | none of its own; the runner's work folders come from the NixOS `github-runners` module (paths not set in this repo) |
| Secrets | `secrets/ledger-rush-keystore.age` -> `/run/agenix/ledger-rush-keystore`; `secrets/ledger-rush-keystore-password.age` -> `/run/agenix/ledger-rush-keystore-password`; runner token `/var/lib/github-runner-auth/ledger-rush-token` |

## How it's set up
Sources: both module files, `hosts/nixos/default.nix`, README "Repository layout" notes on secrets.

**The key (`ledger-rush-signing-key`).**
- The keystore is PKCS12, alias `ledgerrush`, RSA 4096, valid to Nov 2056. Its password opens both store and key.
- Both secrets decrypt (agenix) to `/run/agenix/`. Because the release runner is on, they are mode `0440`, owner `root`, group `ledger-rush-runner`. With the runner off they would be `0400` root-only.
- `cert.pem` is the key's public certificate. Its SHA-256 fingerprint is the read-only option `certSha256` (`89178032...8619` in the module). It is public by nature (it ships in every copy of the game). Nothing else in this repo uses it (unlike Cassini's, it has no passkey role).
- This key never changes: Android only installs an update signed with the same key as the game already on the phone. It is the same setup as Cassini's (your pick, Dec 2 2026: "Same as Cassini").
- `ledger-rush-signing-key-check.service` runs at boot and whenever either secret or `cert.pem` changes. It checks that `cert.pem` matches `certSha256`, that the keystore opens with the password, that the certificate inside matches, and that the private key belongs to it. It prints "Ledger Rush signing key OK: <fingerprint>" or fails, so a broken key shows on the deploy, not on release day. It has no network.

**The runner (`ledger-rush-release`).**
- A GitHub Actions runner (see [GitHub runners](github-runners.md)) named `nixos-ledger-rush`, registered to `https://github.com/riley1802/Ledger-rush` with the extra label `ledger-rush`, running as the system user `ledger-rush-runner`. `replace = true` (re-registering replaces an old entry with the same name).
- Tools on its path: `apksigner` (sign and verify), `gh` (publish the release), `openssl` and `coreutils` (check the certificate's fingerprint), `gnused`.
- Token: `/var/lib/github-runner-auth/ledger-rush-token`, root-only, a fine-grained GitHub token for the Ledger-rush repo only, with "Administration: read and write". It is read only when the runner registers.
- Until the token file exists the runner stays off without failing (`ConditionPathExists`). `github-runner-ledger-rush-token.path` starts it as soon as the file appears.
- Jobs on this runner can read the key, so it serves only the private Ledger-rush repo.
- The release workflow itself lives in the Ledger-rush repo, not here; its steps are not confirmed from this config.
- Two separate runners: this one and [Cassini's](cassini-release-and-signing.md) each have their own user, token and key; neither can read the other's key.

## Hook it up
Save the runner's token once (only needed if the runner is not running yet; check with `systemctl is-active github-runner-ledger-rush.service`).

1. Task: make the token on github.com. Why: the runner needs it to register. GitHub's menu path (from GitHub, not from this repo): your profile picture, Settings, Developer settings, Personal access tokens, Fine-grained tokens, Generate new token. Give it a name and a description such as "Registers the Ledger Rush signing runner on the nixos desktop". Repository access: only `riley1802/Ledger-rush`. Permissions: Administration, read and write. Check: GitHub shows the token once; leave that page open.
2. Task: start the save command first; it waits for input. Why: the file must be root-only and never shown on screen. Check: the cursor sits on an empty line after you type your password.
```sh
sudo install -d -m 0700 /var/lib/github-runner-auth && sudo sh -c 'umask 077; cat > /var/lib/github-runner-auth/ledger-rush-token'
```
3. Task: copy the token from GitHub, paste it into the waiting terminal, press Enter, then Ctrl+D. Why: Ctrl+D ends the input and closes the file. Check: the prompt comes back, and the file is root-only (`-rw-------` `root`):
```sh
sudo ls -l /var/lib/github-runner-auth/
```
4. Task: let the path unit start the runner. Why: it watches for the file. Check: `active`, and on github.com the Ledger-rush repo's Settings, Actions, Runners page lists `nixos-ledger-rush` as Idle.
```sh
systemctl is-active github-runner-ledger-rush.service
```

## Use it
- **Make a release:** run the release workflow in the Ledger-rush repo; its signing job targets this runner by the label `ledger-rush`. Check: the job runs on `nixos-ledger-rush` and a GitHub Release with a signed APK appears. (Workflow name and trigger are in the Ledger-rush repo, not confirmed here.)
- **Confirm the key is healthy:** after any deploy, this should say "Ledger Rush signing key OK":
```sh
journalctl -u ledger-rush-signing-key-check.service -b --no-pager
```
- **See the fingerprint:** `grep -n certSha256 /etc/nixos/modules/services/ledger-rush-signing-key/ledger-rush-signing-key.nix`.

## Start, stop, restart
These ask for your password.
```sh
sudo systemctl restart github-runner-ledger-rush.service
```
```sh
sudo systemctl stop github-runner-ledger-rush.service
```
```sh
sudo systemctl start github-runner-ledger-rush.service
```
Run the key check again:
```sh
sudo systemctl restart ledger-rush-signing-key-check.service
```
Check:
```sh
systemctl is-active github-runner-ledger-rush.service ledger-rush-signing-key-check.service
```

## Health and logs
```sh
systemctl status ledger-rush-signing-key-check.service --no-pager
```
```sh
systemctl status github-runner-ledger-rush.service --no-pager
```
If the token is missing, this shows the condition `ConditionPathExists=/var/lib/github-runner-auth/ledger-rush-token` was not met.
```sh
systemctl status github-runner-ledger-rush-token.path --no-pager
```
```sh
journalctl -u github-runner-ledger-rush.service -n 50 --no-pager
```
That the decrypted key files exist (shows names, owner and mode only, not contents):
```sh
ls -l /run/agenix/ledger-rush-keystore /run/agenix/ledger-rush-keystore-password
```

## Turn it on or off for good
The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md).

Two lines in `hosts/nixos/default.nix`:
- `my.services.ledger-rush-signing-key.enable = true;`
- `my.services.ledger-rush-release.enable = true;`

The runner needs the key: the build refuses `ledger-rush-release` on with `ledger-rush-signing-key` off. Turn the runner off first if you turn both off.

`nixctl enable/disable` do not work for these (each lives in its own folder, so nixctl builds the wrong option name, and `nixctl map` shows them `off` even while on). Edit by hand:

1. Task: go to the repo clone on `staging`. Check: `git status` says "On branch staging".
```sh
cd /etc/nixos && git switch staging && git pull
```
2. Task: change `true` to `false` (or back). In nano: Ctrl+O, Enter, Ctrl+X. Check: `git diff`.
```sh
nano hosts/nixos/default.nix
```
3. Task: commit and push; `check.yml` builds, `promote` moves `main`. Check: green run in the Actions tab.
```sh
git commit -am "ledger-rush-release: off" && git push
```
4. Task: wait about a minute for Comin. Check:
```sh
systemctl is-active github-runner-ledger-rush.service
```

## Change its settings
- `my.services.ledger-rush-signing-key.readerGroup`: set by `ledger-rush-release` to `ledger-rush-runner`; null keeps the key root-only.
- `certSha256` is read-only on purpose. Never change the key or `cert.pem`.
- Runner name, label, repo URL and tools are in `ledger-rush-release.nix`. A token, name, label or URL change makes it register again.
- New token (old one expired or revoked): repeat "Hook it up" steps 1 to 3 (the command overwrites the file), then `sudo systemctl restart github-runner-ledger-rush.service`.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Runner `inactive`, not failed | No token file | `systemctl status github-runner-ledger-rush.service --no-pager` (condition not met) | Hook it up, steps 1 to 3 |
| Runner fails to register | Token expired, wrong repo, or missing Administration permission | `journalctl -u github-runner-ledger-rush.service -n 50 --no-pager` | Make a new token, save it, restart the runner |
| Release jobs wait forever | Runner offline, or job doesn't ask for label `ledger-rush` | Runners page on GitHub; `systemctl is-active github-runner-ledger-rush.service` | Start the runner; fix the job's `runs-on` in the Ledger-rush repo |
| Key check failed: "cert.pem fingerprint ... is not certSha256" | `cert.pem` edited | journal of the check | Restore `cert.pem` from git |
| Key check failed: "keystore certificate ... is not certSha256" or "private key does not match" | Wrong keystore in `secrets/ledger-rush-keystore.age` | journal of the check | Restore the `.age` file from git history |
| Key check failed with an openssl error | Wrong password file | journal of the check | Restore `secrets/ledger-rush-keystore-password.age` from git history |
| `/run/agenix/ledger-rush-*` missing | agenix didn't decrypt (key change or failed activation) | `ls -l /run/agenix/` | After an agenix edit, the new file only appears after a deploy; a restart does not re-decrypt |

## Remove it
1. Turn off `ledger-rush-release`, then `ledger-rush-signing-key` (above). The runner stops; the decrypted files leave `/run/agenix`.
2. What stays: `secrets/ledger-rush-keystore.age`, `secrets/ledger-rush-keystore-password.age` and `cert.pem` in the repo, and the token file. Keep the two `.age` files: losing the key means no more updates for installed copies of the game.
3. The runner may still be listed on GitHub as offline; delete it on the Ledger-rush repo's Runners page if you want. Delete the token file if no longer needed:
```sh
sudo rm /var/lib/github-runner-auth/ledger-rush-token
```
4. To get it back: turn both on (key first); save a token again if you deleted it.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
