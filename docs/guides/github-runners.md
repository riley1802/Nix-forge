# GitHub runners

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/core/github-runner.nix`, `modules/services/cassini-release/cassini-release.nix`, `modules/services/ledger-rush-release/ledger-rush-release.nix` · **Last checked:** 2026-12-06

Three self-hosted GitHub Actions runners live on the desktop. A runner is a background program that picks up jobs from a GitHub repo and runs them on this machine. `nix-forge` runs the config's checks; `cassini` and `ledger-rush` only sign and publish release APKs so the signing keys never leave the desktop.

## At a glance
| | |
|---|---|
| Address | none (background jobs); see them on GitHub under each repo's **Settings, Actions, Runners** |
| Local port | none |
| Unit | `github-runner-nix-forge.service`, `github-runner-cassini.service` (+ `github-runner-cassini-token.path`), `github-runner-ledger-rush.service` (+ `github-runner-ledger-rush-token.path`) |
| Config | the three module files above; workflows in `.github/workflows/` |
| Data | runner state is kept by the NixOS module (folder not set in this repo) |
| Secrets | `/var/lib/github-runner-auth/token`, `/var/lib/github-runner-auth/cassini-token`, `/var/lib/github-runner-auth/ledger-rush-token` (root-only, made by hand, not in git) |

## How it's set up
Source files: `modules/core/github-runner.nix`, `modules/services/cassini-release/cassini-release.nix`, `modules/services/ledger-rush-release/ledger-rush-release.nix`, `.github/workflows/*.yml`, `hosts/nixos/default.nix`, `README.md`, `docs/agents/lessons.md`.

| | nix-forge | cassini | ledger-rush |
|---|---|---|---|
| Repo | `riley1802/Nix-forge` | `riley1802/Cassini` | `riley1802/Ledger-rush` |
| Name on GitHub | `nixos` | `nixos-cassini` | `nixos-ledger-rush` |
| Extra label | `nix-forge` | `cassini` | `ledger-rush` |
| Token file | `/var/lib/github-runner-auth/token` | `/var/lib/github-runner-auth/cassini-token` | `/var/lib/github-runner-auth/ledger-rush-token` |
| Token kind | not set in the config (module default) | `access` (fine-grained, Cassini only, Administration read and write) | `access` (fine-grained, Ledger-rush only, Administration read and write) |
| Runs as | module default user | fixed user `cassini-runner` | fixed user `ledger-rush-runner` |
| Extra tools | findutils, curl, gawk, file | apksigner, gh, coreutils, gnused | apksigner, gh, openssl, coreutils, gnused |
| On/off | core, always on | `my.services.cassini-release.enable = true;` | `my.services.ledger-rush-release.enable = true;` |
| Needs | nothing | `my.services.cassini-signing-key.enable` | `my.services.ledger-rush-signing-key.enable` |

- All three use `replace = true`: when the token, name, label or URL changes, the runner registers again and replaces the old entry on GitHub instead of failing on it.
- The token file is read only when a runner registers.
- **nix-forge** reuses the desktop's `/nix/store`, so checks take minutes and use no GitHub Actions minutes. It can see the NVIDIA cards (`/dev/nvidia0`, `/dev/nvidia1`, `/dev/nvidiactl`, `/dev/nvidia-uvm`, `/dev/nvidia-uvm-tools`) for one-off model tests (Riley's OK, Dec 1). Workflows on it: `check.yml` (see [GitOps and deploys](gitops-and-deploys.md)), and the by-hand `tts-check.yml`, `router-report.yml`. It cannot read the system journal (`docs/agents/lessons.md`).
- **cassini / ledger-rush** (more in [Cassini release and signing](cassini-release-and-signing.md) and [Ledger Rush release and signing](ledger-rush-release-and-signing.md)): the app is built unsigned on GitHub's machines; this runner signs the APK with the key from `secrets/cassini-keystore*.age` or `secrets/ledger-rush-keystore*.age`, checks the certificate, and publishes the GitHub Release. The runner's group is the only non-root reader of the key, so jobs on it can read the key; it serves only its private repo.
- Until its token file exists, the cassini or ledger-rush runner stays **off, not failed** (`ConditionPathExists`). A path unit watches for the file and starts the runner as soon as it appears.

## Hook it up
**Give the cassini (or ledger-rush) runner its token** (about 10 minutes):
1. **Make the token on GitHub.** Why: it lets the runner register. On github.com: your profile picture (top right), **Settings**, **Developer settings** (bottom of the left menu), **Personal access tokens**, **Fine-grained tokens**, **Generate new token**. Name it e.g. `nixos-cassini-runner`, description "Registers the nixos-cassini self-hosted runner on the desktop", repository access **Only select repositories** with `riley1802/Cassini` (or `riley1802/Ledger-rush`), permission **Administration: Read and write**. Generate, keep the page open.
2. **Make the folder** (asks for your password). Why: the token lives in a root-only folder.
```sh
sudo install -d -m 0700 /var/lib/github-runner-auth
```
3. **Start the save command first, then paste.** Run this; it waits for input:
```sh
sudo sh -c 'umask 077; cat > /var/lib/github-runner-auth/cassini-token'
```
Copy the token from the GitHub page, paste it into the terminal, press Enter, then Ctrl+D. For Ledger Rush use `ledger-rush-token` in the path.
4. **Check it started.** The path unit starts the runner by itself.
```sh
systemctl is-active github-runner-cassini.service
```
Check: `active`, and on GitHub the repo's **Settings, Actions, Runners** shows `nixos-cassini` as Idle.

**Point a workflow at a runner:** in that repo's workflow file, `runs-on: [self-hosted, cassini]` (or `ledger-rush`, or `nix-forge` in Nix-forge).

## Use it
Nothing to do day to day; jobs arrive from GitHub. See what ran:
```sh
gh run list --repo riley1802/Nix-forge --limit 5
```
```sh
gh run list --repo riley1802/Cassini --limit 5
```
Run a by-hand workflow on the nix-forge runner (example):
```sh
gh workflow run router-report.yml --repo riley1802/Nix-forge
```

## Start, stop, restart
Each asks for your password. A stopped runner leaves jobs queued on GitHub until it is back.
```sh
sudo systemctl restart github-runner-nix-forge.service
```
```sh
sudo systemctl stop github-runner-cassini.service
```
```sh
sudo systemctl start github-runner-ledger-rush.service
```
Check:
```sh
systemctl is-active github-runner-nix-forge.service github-runner-cassini.service github-runner-ledger-rush.service
```

## Health and logs
```sh
systemctl status github-runner-nix-forge.service --no-pager
```
```sh
systemctl status github-runner-cassini.service --no-pager
```
If the token is missing, the status shows the start condition `ConditionPathExists=/var/lib/github-runner-auth/cassini-token` was not met. That is expected until you add it.
```sh
systemctl status github-runner-cassini-token.path github-runner-ledger-rush-token.path --no-pager
```
```sh
journalctl -u github-runner-nix-forge.service -n 50 --no-pager
```
```sh
nixctl logs github-runner-ledger-rush
```

## Turn it on or off for good
- nix-forge: core, always on. Without it, check.yml never runs and nothing deploys.
- cassini / ledger-rush, through GitOps ([GitOps and deploys](gitops-and-deploys.md)): edit `hosts/nixos/default.nix` by hand and change `my.services.cassini-release.enable = true;` (or `my.services.ledger-rush-release.enable = true;`) to `false`, then commit and push `staging`. Don't use `nixctl disable` for these two: the module files sit in subfolders, so `nixctl` guesses the option name from the path as `my.services.cassini-release.cassini-release`, finds no such line, and still prints `RESULT: OK` without changing anything (read from `tools/nixctl.sh`). For the same reason `nixctl map` lists them as `off` even though they are on.

## Change its settings
- **Another tool on a runner:** add it to `extraPackages` in the module, push.
- **New token:** overwrite the token file (Hook it up, step 3) and restart the runner; `replace = true` handles re-registration.
- **GPU access for nix-forge:** `serviceOverrides` in `modules/core/github-runner.nix`.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Job stays "Queued" / "Waiting for a runner" | Runner down, desktop off, or wrong labels | `systemctl is-active github-runner-nix-forge.service` | Restart it; check `runs-on` labels match |
| cassini runner `inactive`, no error | Token file missing | `systemctl status github-runner-cassini.service --no-pager` | Add the token (Hook it up) |
| Registration error in the journal | Token expired or lacks Administration permission | `journalctl -u github-runner-cassini.service -n 50 --no-pager` | Make a new token, overwrite the file, restart |
| Runner Offline on GitHub but service active | Network or GitHub outage | `journalctl -u github-runner-nix-forge.service -n 50 --no-pager` | Restart the service |
| A job can't see logs (`journalctl` empty inside a job) | The runner can't read the journal (`docs/agents/lessons.md`) | none | Have the service write a world-readable log file, as jarvis-voice does |

## Remove it
1. Turn off the release module(s) and push.
2. What stays: the token files in `/var/lib/github-runner-auth/`, and the runner entry on GitHub (delete it under the repo's **Settings, Actions, Runners**, and revoke the token under **Developer settings**).
3. Delete a token file (asks for your password):
```sh
sudo rm /var/lib/github-runner-auth/cassini-token
```
4. Get it back: enable the module again and put a token in place.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
