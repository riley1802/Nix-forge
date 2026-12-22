---
name: "nix-forge-changes"
description: "Use when changing anything on Riley's NixOS desktop or in the Nix-forge repo from any machine, including Minty: adding or editing a service or module, opening a Nix-forge pull request, linting Nix, checking a deploy, or rolling one back. Also use when asked to run nixctl or edit /etc/nixos from Minty."
---

# Changing the desktop through Nix-forge

The desktop (`nixos`) is set up only by the repo `riley1802/Nix-forge`. A change is a branch and a pull request into `staging` (the default branch). Riley merges it when he says "merge". Then the desktop's runner lints and builds `staging`, and if it is green it moves `main` to that commit. Comin on the desktop polls `main` every 60 s and switches to it. `main` is promote-only: nobody pushes or opens PRs into it.

## Where you are matters

- **On Minty**: the clone is `~/Nix-forge`. There is no `nixctl` and no `/etc/nixos` on Minty. Edit the clone, push a branch, open a PR. Never `ssh` to the desktop to change files or run `nixctl apply`; Comin replaces anything done by hand.
- **On the desktop**: the repo is `/etc/nixos`. `nixctl status` is the first look when something seems wrong. `nixctl apply` is only a local try; the next `main` deploy overwrites it. The skill `nixos-managing` covers `nixctl`.

## The loop

1. `git -C ~/Nix-forge fetch origin && git -C ~/Nix-forge switch -c <topic> origin/staging`.
2. Make the change. Keep it small and in one area.
3. Lint (if `nix` is on this machine; on the desktop it is):
   ```bash
   git ls-files -z '*.nix' | xargs -0 nix run --inputs-from . nixpkgs#nixfmt -- --check
   nix run --inputs-from . nixpkgs#statix -- check .
   nix run --inputs-from . nixpkgs#deadnix -- --fail .
   ```
   No `nix` on Minty: say in the PR that lint and build were not run.
4. Push the branch (`git push -u origin <topic>`), never `main` or `staging`, never force-push.
5. Open the PR into `staging` (`gh pr create --base staging`) with a description: "Before:" paragraph, "After:" paragraph, a short "How", then what you tested and what you could not.
6. Stop. Riley merges. Never merge, approve or auto-merge.

A PR into `staging` gets the lint and build check on the desktop's runner before Riley merges it. Wait for it to be green and say in your report if it isn't.

## Adding a service: the whole checklist

A service is not done until all of these are in the same PR:

1. A module under `modules/<area>/` with a `my.<area>.<name>.enable` option.
2. Turned on in `hosts/nixos/default.nix` with a short comment.
3. The app listens on `127.0.0.1` only. Containers run on Podman and publish ports as `127.0.0.1:HOST:CONTAINER` (the build fails otherwise).
4. The port opened on `tailscale0` only, and its route declared in the service's own module, outside its `mkIf`: `my.network.tailscale.routes = lib.mkOrder N [ { port = PORT; on = cfg.enable; } ];`. The **one** Tailscale Serve unit (`modules/network/tailscale.nix`) writes every route. Never a second Serve unit.
5. A Homepage card in the service's own module (`my.monitoring.homepage.cards.GROUP = lib.mkOrder N [ (hp.card "Name" { ... }) ];` with `hp = config.my.monitoring.homepage.link;`): `href` (the `https://nixos.taile9f484.ts.net:PORT` address), `siteMonitor` (the loopback URL), the right group (Media, Infra, AI, GitHub, Devices), a white icon, official widgets only, no orange. Plus its row in `docs/guides/homepage.md`.
6. A short section in `docs/master-user-guide.md` and a full guide `docs/guides/<service>.md`, written now, not later.
7. Secrets through agenix only. You can't make or read them: write which secret is needed and Riley adds it. Never print, commit or log a secret.

## After a merge

- Promotion: the `check` workflow run on `staging` ends by moving `main`. A red run means nothing was deployed.
- Deploy status: `gh api repos/riley1802/Nix-forge/commits/main/statuses --jq '.[] | select(.context=="deploy/desktop") | "\(.state) \(.description)"'`. Green means the desktop switched. No report within 10 minutes counts as failed.
- On the desktop: `journalctl -u comin.service -n 30 --no-pager`.
- Roll back: a revert PR into `staging` (`git revert <merge>` on a new branch from `origin/staging`). Never force-push `main` or `staging`.

## Gotchas

- `pkexec` drops PATH: `pkexec env "PATH=$PATH" <cmd>`. Never `sudo`.
- After an agenix change the service keeps the old secret until the next switch; a restart alone does not re-read it.
- `*.ts.net` in Chrome is HTTPS-only; check pages with `https://`.

Background: `~/Nix-forge/docs/agents/nix-agent.md`, `docs/guides/gitops-and-deploys.md`.
