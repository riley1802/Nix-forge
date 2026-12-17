# Gemini CLI

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/dev/gemini-cli.nix` · **Last checked:** not yet tested on the desktop (added 2026-12-17)

Gemini CLI is Google's terminal coding agent. It runs Google's Gemini models in Google's cloud, signed in with your own Google account (your Gemini subscription). On the desktop it builds Cassini's job plans, one plan per run, in `~/duet-work/Cassini`, where the hub tests and the Android build already work.

## At a glance
| | |
|---|---|
| Command | `gemini` (Gemini CLI 0.47.0 from nixpkgs-unstable) |
| Sign-in | your Google account, once, on first start; kept in `~/.gemini` (never in Git) |
| Settings | `~/.gemini/settings.json` (yours) |
| Unit | none; it runs only while you use it |
| Where your code goes | the files it reads and your prompts are sent to Google |

## How it's set up
- `modules/core/overlays.nix` takes `gemini-cli` from nixpkgs-unstable (0.47.0; nixos-26.05 has 0.25.2).
- `modules/dev/gemini-cli.nix` installs `gemini`.
- `hosts/nixos/default.nix`: `my.dev.gemini-cli.enable = true;`

## First start (once)
1. **Open a terminal in the repo:** `cd ~/duet-work/Cassini`. Why: Gemini CLI works in the folder it starts in. Check: `git status` shows the Cassini repo.
2. **Start it:** `gemini`. Why: the first start asks how to sign in. Pick **Sign in with Google**; a browser tab opens, sign in with the account that has your Gemini subscription. Check: the prompt box shows and `/about` names your account.

## Use
- **Build one job plan:** in `~/duet-work/Cassini`, run `gemini` and hand it the prompt for that job (one job per run).
- **Check the version:** `gemini --version`.
- **Quit:** `/quit` or Ctrl+C twice.

## Update
The version follows the nixpkgs-unstable pin in `flake.lock`. A pin update in Nix-forge updates it; nothing to do by hand.

## Remove
Set `my.dev.gemini-cli.enable = false;` in `hosts/nixos/default.nix` (or delete the line), merge, and let the deploy run. Your sign-in stays in `~/.gemini` until you delete that folder.

## Troubleshooting
- **`gemini: command not found`:** the deploy hasn't reached the desktop yet. Check: `readlink /run/current-system` changed after the merge.
- **Sign-in page doesn't open:** copy the link it prints into Chrome yourself.
