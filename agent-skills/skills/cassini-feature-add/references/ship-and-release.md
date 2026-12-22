# Shipping a Cassini feature: merge, pin, deploy, release, Fold

Every step here changes something Riley owns. Each section starts only on his word, as SKILL.md says. Report each step's real output before the next.

## 1. Merge (his "merge")

1. Re-check each PR is green and mergeable: `gh pr view <n> -R riley1802/Cassini --json state,mergeable,statusCheckRollup`.
2. Merge in this order, each with the repo's normal merge method (`gh pr merge <n> --merge`):
   1. Cassini part A (hub). Wait until it shows merged.
   2. Cassini part B (app). Its base is `main` but its branch sat on A; after A merges, GitHub shows only B's own commits. If it says it conflicts, stop and tell Riley.
   3. Nix-forge part C (if any), into `staging`.
3. Write down the merge commit of the last Cassini PR: `gh pr view <n> -R riley1802/Cassini --json mergeCommit --jq .mergeCommit.oid`. That is the commit the hub pin moves to.
4. A red or conflicting PR stays open. Say which and why.

## 2. The hub pin PR (needs its own "merge")

Only if part A changed `backend/hub`. A hub change is not live until Nix-forge pins it.

1. In `~/Nix-forge`: `git fetch origin && git switch -c pin-cassini-<feature> origin/staging`. First check `git rev-list --count origin/staging..origin/main` prints 0; if not, staging is behind main (skill `pr-merge-flow`).
2. Get the hash for the new commit. Minty has no `nix`, so ask the desktop (read-only, no root):
   ```bash
   ssh rileyt@nixos "nix flake prefetch github:riley1802/Cassini/<full sha> --json" | jq -r .hash
   ```
   This prints the same `sha256-...` value `fetchFromGitHub` expects (checked Dec 19 against the PR #48 pin: identical).
3. In `modules/cassini/cassini-hub/cassini-hub.nix`, change `rev` and `hash`, and rewrite the comment above them in the existing style: what this pin adds (Cassini PR numbers, date), and what the pin before it was.
4. Add a bullet to `docs/guides/cassini-hub.md` ("How it's set up") saying what the new pin adds and any new setting. If part C already did this, skip.
5. Commit, push the branch, open the PR into `staging` with the Before/After/How description. Title like `cassini-hub: pin Cassini main at the merge of PR #<n> (<feature>)`.
6. Wait for the checks (the desktop runner runs `nix flake check`, which runs the hub tests at the new commit).
7. Tell Riley: "Pin PR #<n> is green. Say merge to deploy it." Wait for "merge", then merge it.

## 3. Deploy check

After the pin PR (or part C) merges:

1. Promotion: watch the `check` workflow on `staging` until promote moves `main`: `gh run list -R riley1802/Nix-forge --branch staging --limit 3`, then `gh run watch <id> -R riley1802/Nix-forge`.
2. Deploy status:
   ```bash
   gh api repos/riley1802/Nix-forge/commits/main/statuses --jq '.[] | select(.context=="deploy/desktop") | "\(.state) \(.description)"' | head -1
   ```
   Green means the desktop switched. Nothing within 10 minutes counts as failed.
3. Hub health: `curl -s https://nixos.taile9f484.ts.net:8443/v1/health`.
4. If the feature added a migration step: `ssh rileyt@nixos "psql -d cassini -Atc 'select max(step) from schema_steps'"` should print the new step number.
5. If the feature added a desktop service: `ssh rileyt@nixos "systemctl is-active <unit>"`.
6. Anything red: stop, show Riley the failing step and its error line, and the fix you propose. A rollback is a `git revert` PR into `staging`, only after he says so.
7. Live run: make the new feature do its job once for real on the desktop (send the new protocol message, call the new tool from chat, or let its watcher's slot come round), then read the hub's log: `ssh rileyt@nixos "journalctl -u cassini-hub -n 80 --no-pager"`. If the journal asks for a password, say so and ask Riley to look instead. Unit tests passing is not this check: the Cards PRs (Dec 19) had every test green while nothing had yet talked to the real FreshRSS or written a real card.

## 4. Release (only if the app changed; his version number)

Raising the version on Cassini `main` makes the desktop runner sign and publish GitHub Release `v<version>` with `Cassini-v<version>.apk`.

1. Read the current numbers: `grep -nE 'versionName|versionCode' app/build.gradle.kts`.
2. Ask: "The app changed. What version should this release be? (now <name>, code <code>)". Use exactly the number he types. `versionCode` goes up by one.
3. Branch `release-<version>` from fresh `origin/main`, change only those two lines, commit "Version <version> (versionCode <code>)", push, open a PR with a description listing the PRs in this release.
4. Checks green, then: "Release PR #<n> is green. Say merge to publish v<version>." Merge on his word.
5. Watch the `Build and sign` run on `main` until it finishes, then check the release exists: `gh release view v<version> -R riley1802/Cassini --json assets --jq '.assets[].name'` should list `Cassini-v<version>.apk`.

## 5. Install on the Fold

1. `phone-tools devices` on Minty. If the Fold (not `emulator-5554`) isn't listed, stop: say the release is ready to install and that you didn't use the Fold. Never ask him to plug it in.
2. Ask: "Install v<version> on the Fold now?" Wait for yes.
3. Download and send the signed release (never a debug build; the Fold only accepts updates signed with Cassini's key):
   ```bash
   gh release download v<version> -R riley1802/Cassini -p 'Cassini-v<version>.apk' -D /tmp/cassini-v<version> --clobber
   phone-tools put-apk /tmp/cassini-v<version>/Cassini-v<version>.apk
   ```
   `put-apk` prints the path on the desktop. Install that path with the `mobile_install_app` tool on the Fold's serial. This is `install -r`: it keeps the app's data.
4. On the Fold never uninstall, clear data, touch other apps or change settings.
5. Ask Riley to open Cassini and check the new feature; give him a short numbered checklist (5 taps at most) of what to look at. His answer is the real test; write it into the report.
