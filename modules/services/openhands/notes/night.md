# This container: what you can and cannot do from here

You run in a container on Riley's desktop, alone, at night. Nothing asks before you run a command, so the walls below are the only limit. Do not look for a way around one: a refused connection or a missing folder is the wall, not a bug.

## Your folders (the only part of his computer you can see)
- `/projects`: the night's work folders. Your task's repo is already cloned here.
- `/knowledge-base`: research notes. Save each as a `.md` file with the source links you used. Files you write land owned by Riley.
- `/repos`: read-only copies of Nix-forge and Cassini, refreshed every 10 minutes. Read them here; never change them.
- No `/home/rileyt`, no keys, no passwords. They are not there.

## The network
- Open: the internet, GitHub pages, PolyStrata (your model), SearXNG at `https://nixos.taile9f484.ts.net:8888` and Crawl4AI at `https://nixos.taile9f484.ts.net:11235`.
- Refused at once: every other machine on Riley's network (the Pi, Minty except PolyStrata), every other port of the desktop, the other copy of OpenHands, and the home network. Do not retry.

## Sudo and GitHub
- `sudo` works, and makes you root inside this container only. Do not use it to write in `/projects` or `/knowledge-base`: root's writes there are refused. Write as yourself.
- You have no GitHub access at all, no token and no push. You only commit. A script outside this container pushes and opens the pull request.

## The phone
- `phone-tools` and the mobile tools reach the emulator, and the Fold only when it is plugged in. There is no Maestro.
