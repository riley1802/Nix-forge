# Your agent skills (Qwen Code and opencode on Minty)

**Device:** Minty · **Hand-made, files in `agent-skills/` and `minty/agent-skills/`** · **Last checked:** 2026-12-08

Skills are short instruction files that teach your local agents your setup, so Qwen4 doesn't guess. Each skill covers one area (your machines, the local models, changing the desktop, the phone tools, and so on) and is loaded only when a task needs it, so the model's context stays small. `my-setup` is the index: it lists every skill and what it covers.

Qwen Code and opencode on Minty read them from links into your Nix-forge clone, so a `git pull` updates them.

## At a glance

| Item | Value |
|---|---|
| Where the skills live | `~/Nix-forge/agent-skills/skills/<name>/SKILL.md` |
| Qwen Code reads | `~/.qwen/skills/<name>` (links) and `~/.qwen/QWEN.md` (always-on rules) |
| opencode reads | `~/.config/opencode/skills/<name>` (links) and `~/.config/opencode/AGENTS.md` → `agent-skills/riley-core.md` |
| Claude Code and Cursor read | `~/.claude/skills/<name>` (links; your pick Dec 19 2026). Cursor's docs list `~/.claude/skills` among the folders it loads |
| Link command | `bash ~/Nix-forge/minty/agent-skills/link-skills.sh` |
| Check command | `bash ~/Nix-forge/minty/agent-skills/link-skills.sh --check` |
| Unit | none (files only) |
| Secrets | none. Skills name key files; they never contain a key |

## The skills

| Skill | Covers |
|---|---|
| `my-setup` | the index: which skill to load for what |
| `my-machines` | desktop, Minty, Pi, Fold: names, users, tailnet, keys, pkexec |
| `local-models` | Qwen4, Qwen3.6 and Flint on PolyStrata: names, context sizes, pictures, freeing the GPU |
| `nix-forge-changes` | changing the desktop from any machine: PR flow, the new-service checklist, lint, deploy check, rollback |
| `nixos-managing` | the `nixctl` command, on the desktop only |
| `android-tooling` | emulator and Fold: adb, Maestro, the mobile tools, the phone gate from Minty |
| `desktop-ai-services` | SearXNG, Crawl4AI, n8n |
| `monitoring-alerts` | health checks, logs, What's running and its phone alerts, ntfy |
| `desktop-core` | disks, Postgres, Podman, Tailscale Serve, firewall, DNS, GPUs, Vaultwarden, runners, Homepage |
| `media-stack` | Jellyfin, Immich, the *arr apps, qBittorrent, the PIA VPN |
| `ledger-rush` | working in the game's repo: what to read, how to test, what never to touch |
| `working-with-riley` | who you are and your rules (the long one) |
| `task-workflow` | from your ask to a verified result |
| `pr-merge-flow` | branches, PRs, merging only on your "merge" |

Each is about 600 to 1,100 tokens, except `working-with-riley` (about 6,600). Only the name and one-line description of each sit in the model's context until it loads one.

## How it's set up

- Every skill is a folder with a `SKILL.md`: a `name`, a `description` that says when to use it, then the facts. The description is what the model sees first, so it lists the words a task would use (port numbers, unit names, "Flint", "emulator").
- Facts in the skills come from the master guide, the service guides, `docs/agents/nix-agent.md`, the host config and the Ledger Rush repo's own rules, as of Dec 8 2026.
- `link-skills.sh` makes one link per skill in each agent's skill folder (Qwen Code, opencode, and `~/.claude/skills` for Claude Code and Cursor). It never deletes a skill or a real folder (it says SKIP); the only thing it removes is a link into this clone whose skill no longer exists (it says PRUNED).
- Your other ~200 skills in `~/.agents/skills` stay as they are. Your skills' names are distinct so they don't collide.

## Hook it up (once, after the merge)

1. **Get the new skills.** Why: the links point into the clone.
   ```bash
   git -C ~/Nix-forge pull
   ```
   Check: the output names `agent-skills/skills/my-setup/SKILL.md` among the new files (or says "Already up to date" if you pulled before).
2. **Link them.** Why: Qwen Code and opencode only see skills in their own folders.
   ```bash
   bash ~/Nix-forge/minty/agent-skills/link-skills.sh
   ```
   Check: the last line is `RESULT: OK, 15 skills linked for Qwen Code and opencode`.

## Use it

Nothing to do: ask Qwen Code or opencode as usual and it loads the skill that fits. To see what it has:

```bash
bash -lc 'qwen -p "List the names of the skills you can load, names only." --max-wall-time 5m'
```

Examples that should pull in a skill: "Is Flint still in use?" (`local-models`), "Add a service to the desktop" (`nix-forge-changes`), "Run the game on the emulator" (`android-tooling`).

After a pull that adds, moves or removes a skill, run the link command again. It adds what is missing and clears links whose skill is gone from the repo. Dec 21, 2026: `nixos-managing` moved from `pi/skills/` to `agent-skills/skills/` and `overnight-agent` was removed, so run it once after pulling that change. Dec 22, 2026: `cassini-feature-add` was removed and `cassini-and-ledger-rush` became `ledger-rush`, so run it once more.

## Start, stop

Nothing runs. Skills take effect at the next Qwen Code or opencode session.

## Health and logs

```bash
bash ~/Nix-forge/minty/agent-skills/link-skills.sh --check
```

Every line `OK` and `RESULT: OK` means both agents have every skill.

## Change its settings

- **Fix a wrong fact:** edit the skill's `SKILL.md` in Nix-forge by PR, then `git pull` on Minty. Links pick it up.
- **New skill:** add `agent-skills/skills/<name>/SKILL.md` and its row in `agent-skills/README.md` and in `my-setup`, then run the link command again after the pull.
- **New lasting rule from you:** goes in `agent-skills/riley-core.md` (if every session needs it) and `working-with-riley`.

## Troubleshooting

| Symptom | Likely cause | Check | Fix |
|---|---|---|---|
| Agent says Flint is retired | old `QWEN.md` or an old clone | `grep -n -i flint ~/.qwen/QWEN.md`; `git -C ~/Nix-forge log -1 --oneline` | `git pull`; fix the line in `QWEN.md` |
| A skill isn't listed | not linked | `--check` shows `MISSING` | run the link command |
| `SKIP ... real folder` | an old copied folder with that name | `ls -la ~/.qwen/skills/` | move that folder aside yourself, then link again |
| Headless `qwen -p` won't load a skill ("cannot prompt") | plan mode can't approve the skill tool | the error in the output | use the default or auto approval mode; the model can also read the `SKILL.md` path directly |
| Answers ignore the skills | `~/.agents/skills` has a skill with a clashing description | the skill it named | ask with the skill name, e.g. "use my-machines" |

## Remove it

```bash
for t in ~/.qwen/skills ~/.config/opencode/skills ~/.claude/skills; do find "$t" -maxdepth 1 -type l -lname "$HOME/Nix-forge/*" -print -delete; done
```

That removes only links into the Nix-forge clone (including the four older ones). The files in the repo stay.

## Tested

- **Dec 8 2026, from the cloud:** `link-skills.sh` run in an empty test home: links all 15, `--check` passes, a real folder with a skill's name is skipped and reported. Every skill's name and description parsed; descriptions 224 to 674 characters (limit 1,024).
- **Dec 19 2026, from the cloud:** after adding `cassini-feature-add` and `~/.claude/skills`, `link-skills.sh` in an empty test home linked all 16 into each of the three folders, and `--check` ended in `RESULT: OK, 16 skills linked`. Skill format checked with skill-creator's validator. Not yet run on Minty.
- **Not yet run on Minty.** Before these skills, the same eight questions to Qwen4 in Qwen Code got Flint ("retired"), the Minty key names and the new-service checklist (Homepage card and guides missing) wrong, and two timed out.
