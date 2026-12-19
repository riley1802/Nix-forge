# agent-skills

Skills that teach Riley's local agents who he is and how he wants to work, so they can stand in when his Claude usage runs out. Written Dec 5 2026 from `soul.md`, `nix-agent.md`, his saved preferences and his December rules. Health and other sensitive details are left out on purpose.

On Minty, Qwen Code (`~/.qwen/skills`) and opencode (`~/.config/opencode/skills`) load them through links into the Nix-forge clone; `bash minty/agent-skills/link-skills.sh` makes the links. Guide: `docs/guides/agent-skills.md`.

Since Dec 8 2026 the setup skills below each cover one area of Riley's machines and services, about 1,000 tokens each, so a model loads only the area a task needs. `my-setup` is the index.

| File | What it is | Loaded | Est. tokens (bytes / 4) |
| --- | --- | --- | --- |
| `riley-core.md` | Who he is, how to talk to him, what to ask before doing | always (the agent's global AGENTS.md) | ~950 |
| `nod-memory-import.md` | The same core facts in Nod's Settings > Memory > Import format | always (Nod's memory index) | ~800 |
| `skills/working-with-riley/SKILL.md` | `soul.md` plus his December 2026 rules | on demand | ~6,650 |
| `skills/task-workflow/SKILL.md` | From his ask to a verified result: talk first, one topic at a time, verify, report, overnight runs, notes | on demand | ~1,070 |
| `skills/overnight-agent/SKILL.md` | How the overnight agent works and how it files what it finds (waits for his OK) | every night prompt; on demand by day | ~1,200 |
| `skills/pr-merge-flow/SKILL.md` | Branches, PRs, merging only on his "merge", deploy check, rollback | on demand | ~720 |
| `../pi/skills/nixos-managing/SKILL.md` | The existing NixOS skill (kept where it is, not copied); `nixctl`, on the desktop only | on demand | ~1,550 |
| `skills/my-setup/SKILL.md` | Index: every skill and what it covers | on demand | ~670 |
| `skills/my-machines/SKILL.md` | Desktop, Minty, Pi, Fold: names, users, tailnet, keys, pkexec | on demand | ~900 |
| `skills/local-models/SKILL.md` | Qwen4, Qwen3.6, Flint on PolyStrata: names, context sizes, pictures, unload | on demand | ~860 |
| `skills/nix-forge-changes/SKILL.md` | Changing the desktop from any machine: PRs, new-service checklist, lint, deploy check | on demand | ~1,040 |
| `skills/android-tooling/SKILL.md` | Emulator and Fold: adb, Maestro, mobile tools, the phone gate from Minty | on demand | ~1,020 |
| `skills/desktop-ai-services/SKILL.md` | Cassini hub, voice, speech, router, SearXNG, Crawl4AI, n8n, Nod | on demand | ~900 |
| `skills/monitoring-alerts/SKILL.md` | Health checks, logs, Prometheus, Loki, Grafana, Uptime Kuma, ntfy | on demand | ~880 |
| `skills/desktop-core/SKILL.md` | Disks, Postgres, Podman, Tailscale Serve, firewall, DNS, GPUs, runners, Homepage | on demand | ~1,000 |
| `skills/media-stack/SKILL.md` | Jellyfin, Immich, *arr apps, qBittorrent, PIA VPN, AV1 loop | on demand | ~800 |
| `skills/cassini-and-ledger-rush/SKILL.md` | The two app repos: what to read, how to test, what never to touch | on demand | ~940 |
| `skills/cassini-feature-add/SKILL.md` | One Cassini feature from idea to the Fold, with Riley at the computer: questions, job file, hub/app/Nix-forge PRs, merge, hub pin, deploy, release, install. Three reference files load as needed | when he asks for a Cassini feature | ~3,434 (+ ~3,385 in references) |

The skills follow the Agent Skills format (`SKILL.md` with `name` and `description` front matter). Where each runtime reads them, checked in each project's source on Dec 4-5 2026:

- Qwen Code: `~/.qwen/QWEN.md` (always) and `~/.qwen/skills/` or `~/.agents/skills/`.
- opencode: `~/.config/opencode/AGENTS.md` and `~/.agents/skills/` (or `~/.config/opencode/skills/`).
- Goose: `~/.config/goose/.goosehints` and `~/.agents/skills/`.
- OpenHands: `AGENTS.md` and `~/.agents/skills/`.
- Nod: skills only from its own source tree, `src/runtime/skills/<name>/SKILL.md`, added when the image is built. Always-on facts go in through its memory import.

When a fact in a setup skill changes (a port, a unit, a model name), fix that skill in the same PR as the change. When Riley states a new lasting rule, update `riley-core.md` (if it applies to every session) and `skills/working-with-riley/SKILL.md`.
