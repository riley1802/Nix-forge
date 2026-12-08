# agent-skills

Skills that teach Riley's local agents who he is and how he wants to work, so they can stand in when his Claude usage runs out. Written Dec 5 2026 from `soul.md`, `nix-agent.md`, his saved preferences and his December rules. Health and other sensitive details are left out on purpose.

Nothing loads these yet. Wiring them into Nod and the coding agent comes in later changes.

| File | What it is | Loaded | Est. tokens (bytes / 4) |
| --- | --- | --- | --- |
| `riley-core.md` | Who he is, how to talk to him, what to ask before doing | always (the agent's global AGENTS.md) | ~950 |
| `nod-memory-import.md` | The same core facts in Nod's Settings > Memory > Import format | always (Nod's memory index) | ~800 |
| `skills/working-with-riley/SKILL.md` | `soul.md` plus his December 2026 rules | on demand | ~6,650 |
| `skills/task-workflow/SKILL.md` | From his ask to a verified result: talk first, one topic at a time, verify, report, overnight runs, notes | on demand | ~1,070 |
| `skills/overnight-agent/SKILL.md` | How the overnight agent on Minty works and how it files what it finds (waits for his OK) | every night prompt; on demand by day | ~1,200 |
| `skills/pr-merge-flow/SKILL.md` | Branches, PRs, merging only on his "merge", deploy check, rollback | on demand | ~720 |
| `../pi/skills/nixos-managing/SKILL.md` | The existing NixOS skill (kept where it is, not copied) | on demand | ~1,550 |

The skills follow the Agent Skills format (`SKILL.md` with `name` and `description` front matter). Where each runtime reads them, checked in each project's source on Dec 4-5 2026:

- Qwen Code: `~/.qwen/QWEN.md` (always) and `~/.qwen/skills/` or `~/.agents/skills/`.
- opencode: `~/.config/opencode/AGENTS.md` and `~/.agents/skills/` (or `~/.config/opencode/skills/`).
- Goose: `~/.config/goose/.goosehints` and `~/.agents/skills/`.
- OpenHands: `AGENTS.md` and `~/.agents/skills/`.
- Nod: skills only from its own source tree, `src/runtime/skills/<name>/SKILL.md`, added when the image is built. Always-on facts go in through its memory import.

When Riley states a new lasting rule, update `riley-core.md` (if it applies to every session) and `skills/working-with-riley/SKILL.md`.
