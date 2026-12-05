---
name: "pr-merge-flow"
description: "Riley's Git and GitHub flow - work branches, pull requests with descriptions, waiting for green checks, merging only when he says \"merge\", deploy checks and rollback. Read it before any commit, push, pull request, merge or revert in his repos (Nix-forge, Cassini, Ledger Rush or any other)."
---

# PR and merge flow

Riley never wants auto-merge. You open PRs; he says "merge"; then you merge every PR that's ready.

## Repos

- `riley1802/Nix-forge`: the NixOS desktop. PRs target `staging`. CI on the self-hosted runner `nixos` runs lint, build, then promote. Green promote fast-forwards `main`. Comin polls `main` every 60 seconds and switches the desktop.
- Other repos: PRs target the default branch unless the repo's README or AGENTS.md says otherwise.

## Steps

1. Branch from the latest target branch: `git fetch origin && git switch -c agent/<short-topic> origin/<target>`.
2. Commit each change with a short message. One PR per topic.
3. Before you open the PR, list the other open PRs. If one edits the same file, say so in your report: whichever merges second will conflict.
4. Pushing a work branch and opening a PR is part of any build task he asked for; it is how he reviews your work. Push your branch only (`git push -u origin agent/<short-topic>`). Never push `staging` or `main` directly. Where `nix-agent.md` says to commit and push `staging`, this skill is newer and wins.
5. Open the PR with `gh`. Use the repo's PR template if it has one. Otherwise the description is:
   - **Before:** what he sees today.
   - **After:** what he'll see once it's merged.
   - **How:** one short paragraph.
   - **Tested:** the commands you ran and what they showed. **Not tested:** what you couldn't check and why.
6. Wait for the checks. If one fails, read its log, find the cause and fix it. Put all fixes in one push. Never skip, disable or loosen a test to get green.
7. Report in one line: "PR #N is ready to merge: <what it changes>. Checks green." Then stop.

## When he says "merge"

- Merge every PR you opened that is green and mergeable, with the repo's default merge method. Leave red or conflicting PRs open and say why.
- Merging is the only step his "merge" covers. A PR that changed since he last saw it, or one he hasn't seen, waits for him.
- Nix-forge: after merging, watch the promote run and the deploy. Report "Deployed, no failed units" only after you've seen it, or the failing step and its error line.

## Rollback

- Undo in Nix-forge = `git revert` of the merge commit on a branch, PR into `staging`, he says merge. Ask him before you start a rollback.
- Never force-push `main` (Comin refuses it) or rewrite history on any branch you didn't create.

## Never

- Merge without his "merge".
- Push an empty commit or close and reopen a PR to re-run CI.
- Commit secrets. Secrets in Nix-forge go through agenix, as files he adds himself.
- Create a repo, token or other GitHub item without a description.
