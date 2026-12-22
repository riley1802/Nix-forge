# GitOps and deploys

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/system/comin.nix`, `modules/system/deploy-report.nix`, `modules/dev/github-runner.nix`, `.github/workflows/check.yml`, `.github/workflows/pr-base.yml` · **Last checked:** 2026-12-08

This is how a change to the config reaches the desktop: you push to the `staging` branch, a check builds it on the desktop's own runner, a green check moves `main`, and Comin on the desktop switches to `main` within about a minute. Afterwards the desktop reports to GitHub whether the deploy really worked.

## At a glance
| | |
|---|---|
| Address | https://github.com/riley1802/Nix-forge (Actions tab and commit statuses) |
| Local port | none you use (Comin's metrics stay on 127.0.0.1; port not set in the config) |
| Unit | `comin.service`, `deploy-report@<commit>.service`, `github-runner-nix-forge.service` |
| Config | `modules/system/comin.nix`, `modules/system/comin-skip-revert.patch`, `modules/system/deploy-report.nix`, `.github/workflows/check.yml`, `.github/workflows/pr-base.yml`, `.githooks/pre-push` |
| Data | your clone at `/etc/nixos`; Comin's deploy key at `/var/lib/comin-auth/deploy_key` |
| Secrets | `secrets/github-deploy-status.age` (decrypted to `/run/agenix/github-deploy-status`, root-only); `/run/agenix/ntfy-passwords` for the failure push |

## How it's set up
Source files: `modules/system/comin.nix`, `modules/system/deploy-report.nix`, `modules/dev/github-runner.nix`, `.github/workflows/check.yml`, `.github/workflows/pr-base.yml`, `.githooks/pre-push`, `flake.nix`, `README.md` ("Git and deploy"), `docs/agents/nix-agent.md`.

The flow:
```text
you: edit in /etc/nixos on staging -> git push origin staging
 or: a pull request into staging -> "merge" on GitHub (same thing: a push to staging)
check.yml on runner "nixos":  lint -> build -> promote (fast-forward main)
Comin on the desktop:         sees new main (polls every 60 s) -> builds -> switches
deploy report on the desktop: checks the switch -> posts "deploy/desktop" to GitHub
watchdog on GitHub's servers: waits up to 10 min for that report
```

**check.yml** (`.github/workflows/check.yml`), runs on the self-hosted runner `nixos` (labels `self-hosted`, `nix-forge`), see [GitHub runners](github-runners.md):
- Starts on a push to `staging`, a hand push to `main`, a pull request into `staging`, or by hand (**Run workflow**). A newer run on the same branch cancels the older one.
- `lint`: `nixfmt --check` on every `.nix` file, `statix check`, `deadnix --fail`.
- `build`: `nix flake check --show-trace` (this also runs the VM tests in `checks/`, for the What's running page and the Cassini hub), then builds the desktop system without switching. On a push it compares the new system with what `main` holds; if they are identical it marks `system_changed=false`.
- `promote` (pushes to `staging` only): fast-forwards `main` to the exact commit that passed. If `main` already contains it (two merges close together), it skips instead of failing. If `main` has commits `staging` lacks, it fails with "staging is behind main" and says how to fix it (see Troubleshooting).
- `watchdog` (runs on `ubuntu-latest`, GitHub's own machine, so it works when the desktop is off): if nothing in the system changed, it posts a green `deploy/desktop` right away. Otherwise it checks every 20 seconds for 10 minutes for the desktop's report and fails if none arrives.
- Pull requests and hand runs only lint and build; they never promote.

**pr-base.yml** (`.github/workflows/pr-base.yml`), runs on `ubuntu-latest`: a pull request aimed at `main` gets a red X, "Wrong base branch". Every PR goes into `staging`. GitHub Free can't lock `main` on a private repo, so this is the guard for PRs, as the pre-push hook is for hand pushes. It exists because PRs went into `main` from Dec 6 to Dec 8, 2026, `staging` fell 65 commits behind, and the promote broke (`docs/agents/lessons.md` has the story).

**Comin** (`modules/system/comin.nix`):
- Pulls `ssh://git@ssh.github.com:443/riley1802/Nix-forge.git` (SSH over port 443 so it works on any network), branch `main` only, every `60` seconds. No testing branch.
- Signs in with a root-only, read-only GitHub deploy key at `/var/lib/comin-auth/deploy_key`. GitHub's host key is pinned in the config.
- Comin 0.14.0 is patched (`comin-skip-revert.patch`, upstream fix nlewo/comin commit 9f2ada8) because without it a revert of the latest change was skipped and never deployed. Drop the patch once a Comin release includes that commit.
- Its metrics listen on localhost only.
- Comin refuses a `main` that was force-pushed.

**Deploy report** (`modules/system/deploy-report.nix`), plain code:
1. After each Comin deployment, a hook writes Comin's result to `/run/deploy-report/<commit>` and starts `deploy-report@<commit>.service`.
2. That unit checks, in order: Comin said `done`; after 30 seconds, `/run/current-system` is the system Comin built for that commit; `systemctl --failed` is empty.
3. It posts the commit status `deploy/desktop` to GitHub: `success` ("Deployed; system matches; no failed units") or `failure` with the reason (cut to 140 characters).
4. On failure it also pushes to [ntfy](ntfy.md) topic `deploy` on this machine, title "Desktop deploy failed (<short commit>)", priority high. A good deploy sends nothing.

The token is a fine-grained GitHub token for Nix-forge only with "Commit statuses: read and write", from `secrets/github-deploy-status.age`.

`comin.service` is the standard unit name of the Comin NixOS module; the repo does not spell it out.

## Hook it up
- **One-time: block hand pushes to main from this machine.** GitHub Free can't lock `main` on a private repo, so a push straight to `main` would skip the check and still deploy. Why: the hook refuses it. Run once:
```sh
git -C /etc/nixos config core.hooksPath .githooks
```
Check:
```sh
git -C /etc/nixos config core.hooksPath
```
It prints `.githooks`.
- **Phone alerts:** subscribe to the ntfy topic `deploy` in the ntfy app (user `rileyt`). That is the only push you get, and only for a failed deploy.
- **GitHub CLI:** `gh` is installed system-wide; the `gh` commands below need you signed in (`gh auth status`).

## Use it
**Make a change and deploy it** (about 5 to 15 minutes end to end; a large rebuild can take longer):
1. **Go to the repo and the right branch.** Why: only `staging` is checked and promoted.
```sh
cd /etc/nixos
```
```sh
git switch staging
```
```sh
git pull --ff-only origin staging
```
Check: `git status` says `On branch staging` and "up to date".
2. **Edit.** Change a module file, or flip a module with `nixctl enable GROUP/NAME` / `nixctl disable GROUP/NAME` (see [nixctl](nixctl.md)). Why: on/off lines live in `hosts/nixos/default.nix`.
3. **Optional quick test on the desktop.** Why: catches typos in seconds instead of waiting for CI. Changes nothing on the system.
```sh
nixctl check
```
Check: `RESULT: OK the config evaluates`.
4. **Commit and push.**
```sh
git add -A
```
```sh
git commit -m "what changed"
```
```sh
git push origin staging
```
Check: the push prints `staging -> staging`.

   **From another machine or an agent:** push a work branch and open a pull request with base `staging` (the repo's default branch is `main`, so set the base by hand). Its checks run `lint` and `build` only. Merging it is the push to `staging` that steps 5 and 6 follow.
5. **Watch the check.** Why: main only moves if it is green.
```sh
gh run list --repo riley1802/Nix-forge --workflow check.yml --limit 5
```
```sh
gh run watch --repo riley1802/Nix-forge
```
Check: `lint`, `build`, `promote` all green. On github.com: the repo's **Actions** tab, workflow **check**.
6. **Confirm the desktop switched.** Why: green CI only means it built; the report says it runs.
```sh
gh api repos/riley1802/Nix-forge/commits/main/statuses --jq '.[] | select(.context=="deploy/desktop") | "\(.state) \(.description)"'
```
Check: the first line is `success Deployed; system matches; no failed units` (or `success No system change; Comin skips this commit`).
```sh
journalctl -u comin.service -n 30 --no-pager
```

## What you see when a deploy fails
| Where it failed | What you see | What happened to the desktop |
|---|---|---|
| `lint` or `build` | Red X on the check run in GitHub Actions (and on the commit) | Nothing. `main` did not move |
| `promote` | Red X on the promote job | Nothing deployed |
| Comin's build or switch, a failed unit, or the wrong system running | Commit status `deploy/desktop` red with the reason; the watchdog job turns red; an ntfy push on topic `deploy` "Desktop deploy failed (abc1234)" with the reason | Comin tried it. Read the reason: e.g. "Failed units: cassini-voice.service" |
| Desktop off or Comin stuck | No report; after 10 minutes the watchdog posts `failure` "No deploy report from the desktop within 10 minutes" | Nothing yet; it deploys when the desktop is back |

Read the failure on the desktop:
```sh
systemctl --failed --no-pager
```
```sh
journalctl -u 'deploy-report@*' -n 40 --no-pager
```
```sh
journalctl -u comin.service -n 80 --no-pager
```

## Undo a bad change
1. **Revert on staging.** Why: a new commit that undoes the bad one goes through the same check, so main stays clean. Never force-push `main`; Comin refuses it.
```sh
cd /etc/nixos
```
```sh
git switch staging
```
```sh
git pull --ff-only origin staging
```
```sh
git log --oneline -5
```
Find the bad commit's short id in that list, then (replace `abc1234`):
```sh
git revert --no-edit abc1234
```
```sh
git push origin staging
```
Check: check.yml runs, promotes, and `deploy/desktop` turns green for the revert commit. The Comin patch makes sure a revert is deployed.
2. **If the desktop is too broken for the runner to build** (the runner lives on the desktop, so checks wait while it is down): go back locally first.
```sh
nixctl rollback
```
That returns the running system to the previous version right away. Then push the revert as above so `main` matches; Comin deploys whatever the next new `main` commit says. If the desktop won't boot, pick the previous generation in the boot menu (systemd-boot lists every kept NixOS version).

## Start, stop, restart
Each asks for your password (pkexec). Stopping Comin pauses all deploys until it starts again (or the next boot).
```sh
pkexec systemctl stop comin.service
```
```sh
pkexec systemctl start comin.service
```
```sh
pkexec systemctl restart comin.service
```
Check:
```sh
systemctl is-active comin.service
```
Re-run a failed report by hand for a commit (full 40-character id; asks for your password). It needs `/run/deploy-report/<commit>` from the hook, so it only works soon after that deploy in the same boot:
```sh
pkexec systemctl start deploy-report@FULLCOMMITID.service
```

## Health and logs
```sh
systemctl status comin.service --no-pager
```
```sh
readlink -f /run/current-system
```
```sh
git -C /etc/nixos log -1 --oneline origin/main
```
(`origin/main` is only as fresh as your last `git fetch`.)
```sh
systemctl list-units 'deploy-report@*' --all --no-pager
```
```sh
systemctl --failed --no-pager
```
```sh
gh run list --repo riley1802/Nix-forge --workflow check.yml --limit 5
```

## Turn it on or off for good
Comin, the deploy report and the runner have no on/off switch; they are always on and `nixctl disable` refuses them. To stop auto-deploys for good you would delete or edit `modules/system/comin.nix`, which is a change for a careful session, not a quick toggle. For a short pause, stop `comin.service` (above).

## Change its settings
- **Poll interval:** `poller.period = 60;` in `modules/system/comin.nix`.
- **Report wait after switch:** `settleSeconds = 30;` in `modules/system/deploy-report.nix`.
- **Watchdog wait:** `seq 1 30` and `sleep 20` (10 minutes) in `.github/workflows/check.yml`.
- **Failure push topic:** the `http://127.0.0.1:2586/deploy` line in `modules/system/deploy-report.nix`.
- **Replace the deploy-status token** (it is fine-grained, Nix-forge only, Commit statuses read and write): from `/etc/nixos`, `AGENIX_RULES=secrets/secrets.nix agenix -e github-deploy-status.age`, paste the new token, save, commit, push `staging`.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Check run stays "Queued" | Runner on the desktop down or desktop off | `systemctl is-active github-runner-nix-forge.service` | See [GitHub runners](github-runners.md) |
| Push to main refused by "pre-push" | The hook is doing its job | none | Push `staging` instead |
| Push refused "non-fast-forward" on staging | Someone (a PR merge) pushed first | `git status` | `git pull --rebase origin staging`, push again |
| `promote` red: "staging is behind main" | Something landed on `main` without going through `staging` (a PR into `main`) | `git fetch origin && git rev-list --count origin/staging..origin/main` prints more than 0 | On a new branch from `origin/staging`: `git merge origin/main`, push the branch, open a PR into `staging`, merge it. Never force-push either branch |
| PR has a red X "Wrong base branch" | It was opened into `main` | the PR's base on GitHub | Change the base to `staging`: **Edit** next to the PR title, or `gh api -X PATCH repos/riley1802/Nix-forge/pulls/N -f base=staging` |
| Check green, desktop not changed after 2 min | Comin can't fetch (deploy key, network) | `journalctl -u comin.service -n 80 --no-pager` | Check the key exists (`pkexec test -f /var/lib/comin-auth/deploy_key && echo ok`) and network |
| `deploy/desktop` red "Failed units: X" | A service failed after the switch | `nixctl logs X` | Fix the module or revert, push |
| `deploy/desktop` red "Running system is not this commit's system" | Switch didn't take or a local `nixctl apply/rollback` changed it | `readlink -f /run/current-system` | Push a new commit or restart Comin |
| Report never posts, journal shows curl 401/403 | Deploy-status token expired | `journalctl -u 'deploy-report@*' -n 40 --no-pager` | Replace the token (above) |
| No ntfy push for a failed deploy | ntfy down or no `apps_token` line | `journalctl -u 'deploy-report@*' -n 40 --no-pager` | Look for "ntfy publish failed" or "no apps_token" |
| A revert didn't deploy | Patch missing after a Comin upgrade | `git -C /etc/nixos log -3 --oneline -- modules/system/comin.nix` | Keep `comin-skip-revert.patch` until upstream has commit 9f2ada8 |

**nixctl apply and GitOps:** `nixctl apply` switches the desktop and commits locally, but does not push. The desktop then runs something `main` doesn't have, and the next new `main` commit Comin deploys replaces it. Push your change to `staging` so the two agree. `/etc/nixos` gets the deployed commits by itself (`nixctl sync`, see [nixctl](nixctl.md)).

## Remove it
Not something to remove: without Comin nothing reaches the desktop from GitHub, and without the report you lose the green/red deploy status. If you ever did, `/var/lib/comin-auth/deploy_key` stays on disk and the deploy key stays registered on GitHub until you delete it there.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
