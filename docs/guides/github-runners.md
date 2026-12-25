# GitHub runners

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/dev/github-runner.nix`, `modules/dev/ledger-rush-release/ledger-rush-release.nix` · **Last checked:** 2026-12-24

Two self-hosted GitHub Actions runners live on the desktop. A runner is a background program that picks up jobs from a GitHub repo and runs them on this machine. `nix-forge` runs the config's checks; `ledger-rush` only signs and publishes the game's release APKs, so the signing key never leaves the desktop. A third one, for Cassini, was removed in Dec 2026 ([what it left](cassini-removed.md)).

## At a glance
| | |
|---|---|
| Address | none (background jobs); see them on GitHub under each repo's **Settings, Actions, Runners** |
| Local port | none |
| Unit | `github-runner-nix-forge.service`, `github-runner-ledger-rush.service` (+ `github-runner-ledger-rush-token.path`) |
| Config | the two module files above; workflows in `.github/workflows/` |
| Data | runner state is kept by the NixOS module (folder not set in this repo) |
| Secrets | `/var/lib/github-runner-auth/token`, `/var/lib/github-runner-auth/ledger-rush-token` (root-only, made by hand, not in git) |

## How it's set up
Source files: `modules/dev/github-runner.nix`, `modules/system/overlays.nix`, `flake.nix`, `modules/dev/ledger-rush-release/ledger-rush-release.nix`, `.github/workflows/*.yml`, `hosts/nixos/default.nix`, `README.md`, `docs/agents/lessons.md`.

| | nix-forge | ledger-rush |
|---|---|---|
| Repo | `riley1802/Nix-forge` | `riley1802/Ledger-rush` |
| Name on GitHub | `nixos` | `nixos-ledger-rush` |
| Extra label | `nix-forge` | `ledger-rush` |
| Token file | `/var/lib/github-runner-auth/token` | `/var/lib/github-runner-auth/ledger-rush-token` |
| Token kind | not set in the config (module default) | `access` (fine-grained, Ledger-rush only, Administration read and write) |
| Runs as | module default user | fixed user `ledger-rush-runner` |
| Extra tools | findutils, curl, gawk, file | apksigner, gh, openssl, coreutils, gnused |
| On/off | always on (no on/off switch) | `my.dev.ledger-rush-release.enable = true;` |
| Needs | nothing | `my.dev.ledger-rush-signing-key.enable` |

- Both run the same runner version, `github-runner` 2.338.2 (Dec 24, 2026). It comes from its own flake input, `nixpkgs-github-runner` (nixos-26.05 locked newer than the rest of the system), set in `modules/system/overlays.nix`. That way the runner can move on its own when GitHub stops taking an old version, without updating every other package. The runner can't update itself here: the Nix store is read-only.
- Both use `replace = true`: when the token, name, label or URL changes, the runner registers again and replaces the old entry on GitHub instead of failing on it.
- The token file is read only when a runner registers.
- **nix-forge** reuses the desktop's `/nix/store`, so checks take minutes and use no GitHub Actions minutes. It can see the NVIDIA cards (`/dev/nvidia0`, `/dev/nvidia1`, `/dev/nvidiactl`, `/dev/nvidia-uvm`, `/dev/nvidia-uvm-tools`) for one-off model tests (Riley's OK, Dec 1). Workflows on it: `check.yml` (see [GitOps and deploys](gitops-and-deploys.md)). It cannot read the system journal (`docs/agents/lessons.md`).
- **ledger-rush** (more in [Ledger Rush release and signing](ledger-rush-release-and-signing.md)): the game is built unsigned on GitHub's machines; this runner signs the APK with the key from `secrets/ledger-rush-keystore*.age`, checks the certificate, and publishes the GitHub Release. The runner's group is the only non-root reader of the key, so jobs on it can read the key; it serves only its private repo.
- Until its token file exists, the ledger-rush runner stays **off, not failed** (`ConditionPathExists`). A path unit watches for the file and starts the runner as soon as it appears.

## Hook it up
**Give the ledger-rush runner its token** (about 10 minutes):
1. **Make the token on GitHub.** Why: it lets the runner register. On github.com: your profile picture (top right), **Settings**, **Developer settings** (bottom of the left menu), **Personal access tokens**, **Fine-grained tokens**, **Generate new token**. Name it e.g. `nixos-ledger-rush-runner`, description "Registers the nixos-ledger-rush self-hosted runner on the desktop", repository access **Only select repositories** with `riley1802/Ledger-rush`, permission **Administration: Read and write**. Generate, keep the page open.
2. **Make the folder** (asks for your password). Why: the token lives in a root-only folder.
```sh
sudo install -d -m 0700 /var/lib/github-runner-auth
```
3. **Start the save command first, then paste.** Run this; it waits for input:
```sh
sudo sh -c 'umask 077; cat > /var/lib/github-runner-auth/ledger-rush-token'
```
Copy the token from the GitHub page, paste it into the terminal, press Enter, then Ctrl+D.
4. **Check it started.** The path unit starts the runner by itself.
```sh
systemctl is-active github-runner-ledger-rush.service
```
Check: `active`, and on GitHub the repo's **Settings, Actions, Runners** shows `nixos-ledger-rush` as Idle.

**Point a workflow at a runner:** in that repo's workflow file, `runs-on: [self-hosted, ledger-rush]` (or `nix-forge` in Nix-forge).

## Use it
Nothing to do day to day; jobs arrive from GitHub. See what ran:
```sh
gh run list --repo riley1802/Nix-forge --limit 5
```
```sh
gh run list --repo riley1802/Ledger-rush --limit 5
```
Run the check by hand on the nix-forge runner:
```sh
gh workflow run check.yml --repo riley1802/Nix-forge
```

## Start, stop, restart
Each asks for your password. A stopped runner leaves jobs queued on GitHub until it is back.
```sh
sudo systemctl restart github-runner-nix-forge.service
```
```sh
sudo systemctl stop github-runner-ledger-rush.service
```
```sh
sudo systemctl start github-runner-ledger-rush.service
```
Check:
```sh
systemctl is-active github-runner-nix-forge.service github-runner-ledger-rush.service
```

## Health and logs
```sh
systemctl status github-runner-nix-forge.service --no-pager
```
```sh
systemctl status github-runner-ledger-rush.service --no-pager
```
If the token is missing, the status shows the start condition `ConditionPathExists=/var/lib/github-runner-auth/ledger-rush-token` was not met. That is expected until you add it.
```sh
systemctl status github-runner-ledger-rush-token.path --no-pager
```
```sh
journalctl -u github-runner-nix-forge.service -n 50 --no-pager
```
```sh
nixctl logs github-runner-ledger-rush
```

## Turn it on or off for good
- nix-forge: always on (no on/off switch). Without it, check.yml never runs and nothing deploys.
- ledger-rush, through GitOps ([GitOps and deploys](gitops-and-deploys.md)): edit `hosts/nixos/default.nix` by hand and change `my.dev.ledger-rush-release.enable = true;` to `false`, then commit and push `staging`. Don't use `nixctl disable` for it: the module file sits in a subfolder, so `nixctl` guesses the option name from the path as `my.dev.ledger-rush-release.ledger-rush-release`, finds no such line, and still prints `RESULT: OK` without changing anything (read from `tools/nixctl.sh`). For the same reason `nixctl map` lists it as `off` even though it is on.

## Change its settings
- **Another tool on a runner:** add it to `extraPackages` in the module, push.
- **New token:** overwrite the token file (Hook it up, step 3) and restart the runner; `replace = true` handles re-registration.
- **GPU access for nix-forge:** `serviceOverrides` in `modules/dev/github-runner.nix`.
- **Newer runner version** (GitHub warns "Runner Version X will no longer be able to run jobs on <date>"): move just the runner's input, on `staging`, then PR as usual:
  ```sh
  nix flake update nixpkgs-github-runner
  ```
  ```sh
  nix eval --raw .#nixosConfigurations.nixos.config.services.github-runners.nix-forge.package.version
  ```
  Check: it prints the new version. Newest runner releases: https://github.com/actions/runner/releases. If nixos-26.05 doesn't have a new enough one yet, the unstable pin may (`unstable.github-runner` in the same file).
  The deploy restarts both runners. A job running at that moment is cut off, so merge when no job is running on either one.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Job stays "Queued" / "Waiting for a runner" | Runner down, desktop off, or wrong labels | `systemctl is-active github-runner-nix-forge.service` | Restart it; check `runs-on` labels match |
| ledger-rush runner `inactive`, no error | Token file missing | `systemctl status github-runner-ledger-rush.service --no-pager` | Add the token (Hook it up) |
| Registration error in the journal | Token expired or lacks Administration permission | `journalctl -u github-runner-ledger-rush.service -n 50 --no-pager` | Make a new token, overwrite the file, restart |
| Runner Offline on GitHub but service active | Network or GitHub outage | `journalctl -u github-runner-nix-forge.service -n 50 --no-pager` | Restart the service |
| Job annotation "Runner Version X will no longer be able to run jobs on <date>" | GitHub retires old runner versions; this runner can't update itself | `journalctl -u github-runner-nix-forge.service -b --no-pager \| grep 'Current runner version' \| tail -1` | Newer runner version, under Change its settings |
| A job can't see logs (`journalctl` empty inside a job) | The runner can't read the journal (`docs/agents/lessons.md`) | none | Have the service write a world-readable log file |

## Remove it
1. Turn off the release module(s) and push.
2. What stays: the token files in `/var/lib/github-runner-auth/`, and the runner entry on GitHub (delete it under the repo's **Settings, Actions, Runners**, and revoke the token under **Developer settings**).
3. Delete a token file (asks for your password):
```sh
sudo rm /var/lib/github-runner-auth/ledger-rush-token
```
4. Get it back: enable the module again and put a token in place.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.

**Dec 24, 2026 (runner 2.337.0 → 2.338.2):** before the change, both runners logged `Current runner version: '2.337.0'`, and GitHub annotated every job with "Runner Version 2.337.0 will no longer be able to run jobs on December 25, 2026". Both runner options then evaluated to 2.338.2. A diff against the running system showed that only `github-runner`, its own runtime (dotnet 8.0.34, nodejs and libraries from the new input), the two runner units and their configure scripts changed. The repo's nixfmt, statix and deadnix checks and the full system build passed. Reading the version after the deploy: the `journalctl ... grep 'Current runner version'` line under Troubleshooting.
