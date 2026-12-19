---
name: "my-setup"
description: "Use first when unsure which of Riley's skills fits a task about his machines, homelab, local models, apps or repos, or when asked what his setup is or where something runs. Lists every one of his skills and what each covers."
---

# Riley's setup: which skill to load

Load the one narrow skill that fits; load a second only when the task really spans two. Skill names are exact: don't guess a name that isn't in this table.

| Skill | Load it when the task is about |
| --- | --- |
| `working-with-riley` | who Riley is, how to talk to him, his rules and picks (long: load it for anything he will read or decide) |
| `task-workflow` | carrying a task from his ask to a verified result: talk first, one topic at a time, report |
| `pr-merge-flow` | branches, PRs, merging only on his "merge", rollback |
| `overnight-agent` | the night agent on Minty: how a night runs, how it files what it finds |
| `my-machines` | which machine you're on, reaching the others, tailnet names, keys, pkexec |
| `local-models` | Qwen4, Qwen3.6, Flint, PolyStrata on Minty, context sizes, pictures, freeing the GPU |
| `nix-forge-changes` | changing the desktop from any machine: PR flow, new-service checklist, lint, deploy check |
| `nixos-managing` | the `nixctl` command, **on the desktop only** |
| `android-tooling` | emulator and Fold: adb, Maestro, mobile tools, the phone gate from Minty |
| `android-ui-testing` | the full UI test loop, on the desktop (installed there by `android-agents-setup`) |
| `desktop-ai-services` | Cassini hub, voice, speech, router, SearXNG, Crawl4AI, n8n, Nod |
| `monitoring-alerts` | health checks, logs, Prometheus, Loki, Grafana, Uptime Kuma, ntfy alerts |
| `desktop-core` | disks, Postgres, Podman, Tailscale Serve, firewall, DNS, GPUs, Vaultwarden, runners, Homepage |
| `media-stack` | Jellyfin, Immich, the *arr apps, qBittorrent, the PIA VPN, media folders, the AV1 loop |
| `cassini-and-ledger-rush` | working in the Cassini or Ledger Rush repos: what to read, test, never touch |
| `cassini-feature-add` | adding or changing a Cassini feature end to end, with Riley at the computer (not for Gemini) |

The many other skills in `~/.agents/skills` are general-purpose. For anything about Riley's own machines, these come first.

## Not covered by a skill yet

Minty's other pieces (opencode, Open WebUI, Hermes, `qwen serve` for the phone on 4170, MX Bikes mods, Timeshift) and the Pi (Pi-hole): read the matching section of `~/Nix-forge/docs/master-user-guide.md`, which links each full guide in `docs/guides/`.

## Three rules that hold everywhere

- Root is `pkexec`, never `sudo`.
- Never print, commit or paste a secret.
- Riley decides: never merge, never pick for him. One question at a time, with the facts.
