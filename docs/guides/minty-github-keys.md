# GitHub keys on Minty

Minty talks to GitHub over SSH with two keys. The account key lets you and local agents (opencode on Qwen4, overnight runs) pull **and push** any of your repos. The deploy key is read-only and only reaches Nix-forge.

## At a glance

| Key | File | GitHub place | Reaches | Used by |
|---|---|---|---|---|
| Account key | `~/.ssh/github_minty` | your account: Settings > SSH and GPG keys, title "Minty laptop: push/pull for Riley and local AI agents (opencode, Qwen4)" | every repo you can reach, read + write | anything using `git@github.com:...` |
| Deploy key | `~/.ssh/nixforge_deploy` | Nix-forge: Settings > Deploy keys | Nix-forge only, read-only | only remotes written `git@github-nixforge:...` |

`~/.ssh/config` picks the key:

```
Host github.com
  User git
  IdentityFile ~/.ssh/github_minty
  IdentitiesOnly yes

Host github-nixforge
  HostName github.com
  User git
  IdentityFile ~/.ssh/nixforge_deploy
  IdentitiesOnly yes
```

The Nix-forge clone is `~/Nix-forge`, remote `git@github.com:riley1802/Nix-forge.git` (account key). opencode's skills link into it (see [opencode.md](opencode.md#your-skills-how-it-knows-you)).

## Use it

1. **Pull:** `git -C ~/Nix-forge pull`. Why: updates the repo and, through the links, opencode's skills. Check: it prints `Already up to date.` or a list of changed files.
2. **Clone another repo:** `git clone git@github.com:riley1802/<repo>.git`. Why: the account key reaches all your repos. Check: the folder appears with files in it.
3. **Push:** from a work branch, `git push -u origin <branch>`. Why: never push `staging` or `main` directly; open a PR. Check: GitHub prints a "Create a pull request" link.

## Check it works

1. **Key accepted:** `ssh -T git@github.com`. Expect `Hi riley1802! You've successfully authenticated, but GitHub does not provide shell access.` (exit code 1 is normal here).
2. **Push allowed, nothing sent:** `git -C ~/Nix-forge push --dry-run origin HEAD`. Expect `Everything up-to-date` or a `[new branch]` line, and no `Permission denied`.

## Commit name and email

Git on Minty has no global `user.name` / `user.email` yet, so commits (yours or an agent's) fail with "Please tell me who you are". Set them once, with the name and email you want on commits:

```sh
git config --global user.name "<name>"
git config --global user.email "<email>"
```

Check: `git config --global --get user.name` prints it.

## Common problems

- **`Permission denied (publickey)`:** the key isn't on GitHub or `~/.ssh/config` lost its `Host github.com` block. Run `ssh -vT git@github.com 2>&1 | grep Offering` to see which key is offered; it should be `github_minty`.
- **A prompt for a username:** the remote is `https://...`. Fix: `git -C ~/Nix-forge remote set-url origin git@github.com:riley1802/Nix-forge.git`.
- **Push says shallow update not allowed:** the clone is shallow. Fix: `git -C ~/Nix-forge fetch --unshallow`.

## Remove or replace a key

- **Account key:** delete it on GitHub (Settings > SSH and GPG keys > Delete), then `rm ~/.ssh/github_minty ~/.ssh/github_minty.pub` and drop its `Host github.com` block. To replace, make a new one with `ssh-keygen -t ed25519 -N "" -C "minty-github-account" -f ~/.ssh/github_minty` and add the `.pub` on GitHub.
- **Deploy key:** delete it on Nix-forge's Deploy keys page, then `rm ~/.ssh/nixforge_deploy*` and its `Host github-nixforge` block. Nothing needs it while the clone uses the account key.

## Tested

Run on Minty on Dec 6, 2026, after the account key was added:

- `ssh -T git@github.com` replied "Hi riley1802! You've successfully authenticated, but GitHub does not provide shell access."
- `~/Nix-forge` was switched to `git@github.com:riley1802/Nix-forge.git` and given its full history (`git fetch --unshallow`).
- `git push --dry-run origin HEAD` replied "Everything up-to-date" and exited normally, so GitHub accepts the key for pushing. Nothing was pushed.
- The read-only deploy key worked earlier the same day: "Hi riley1802/Nix-forge! You've successfully authenticated".
- Not tested: a real commit and push (git user.name and user.email are still empty).
