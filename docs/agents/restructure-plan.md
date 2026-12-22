# Restructure plan (temporary)

Working plan for restructuring and cleaning up this repo, December 2026. **Delete this file before the last stage merges.**
Read `README.md`, `agent/nixos-managing/SKILL.md` (layout rules, one feature one file, hub pattern R2) and the rest of `docs/agents/` first. Base: `staging` at `925acf4`.

## Rules for every stage

- One pull request per stage into `staging`, in this order. The owner says "merge" for each one; nobody else merges. Merging deploys to the desktop (`check.yml`, promote, Comin).
- After each merge, confirm the `deploy/desktop` status and that no unit failed before the next stage is merged.
- Every choice below is settled. If something that isn't settled comes up, ask the owner. Don't pick.
- No half builds. Say something works only with real output behind it.
- `pkexec`, never `sudo`, in anything written. No orange in any design. ntfy stays quiet unless something is wrong; don't send test messages to the phone unasked.
- The same pull request updates `docs/master-user-guide.md`, the guide in `docs/guides/`, the README, the skills in `agent-skills/` and `docs/agents/nix-agent.md` for whatever it changes.
- Run `nixfmt --check`, `statix`, `deadnix`, `nix flake check` and a full build.
- **This repo is public, and so are its Actions logs.** Don't put database contents, monitor lists, workflow names or addresses in a log, a commit or a pull request.

### Root steps

The database move and the deletes run as one-time units in the config, so the owner's merge sets them off and nobody types a password.

- Exact names, no wildcards. Safe to run twice. Refuses, and changes nothing, if any of its checks fail. Logs what it did.
- Spelled out step by step in its own pull request, and removed from the config in a later one.
- No standing password-free root, no looser polkit rules, no wider `agent-access`. If a step can't be done this way, or a safety check stops it, stop and report.

## Stage 1: alerts, then cuts

What's running takes over Uptime Kuma's phone alerts **before** Uptime Kuma goes, so there is no gap. Prove the alert path works, and list which of Kuma's live monitors are and aren't covered.

**Cut** (module, on/off line, Tailscale route, firewall port, Homepage card, guide, mentions in docs and skills):

| What | Where |
|---|---|
| Uptime Kuma | `modules/services/uptime-kuma.nix`, port 3001 |
| Grafana and its dashboards | `modules/infra/grafana.nix`, `modules/infra/grafana-dashboards/`, port 3000 |
| Prometheus (the server) | `modules/infra/prometheus.nix`, port 9090 |
| Loki | `modules/infra/loki.nix`, port 3100 |
| Fluent Bit | `modules/infra/fluent-bit.nix` |
| Portainer | `modules/infra/portainer.nix`, port 9443 |
| homelab-ask-bot | `modules/services/homelab-ask-bot.nix`, `packages/homelab-ask-bot/` |
| nixctl-bridge | `modules/services/nixctl-bridge.nix`, loopback 8094 |
| Qwen Code on the desktop | `modules/dev/qwen-code.nix`, `qwen-code` in `overlays.nix`, the Qwen part of `android-agents-setup` in `modules/dev/android-testing.nix` |
| Cinnamon | `modules/desktop/cinnamon.nix` |
| KDE Discover | comes with Plasma |
| Screen reader and its voices | `services.orca` and `services.speechd`, both on through Plasma |
| Committed bytecode | `modules/services/message-router/__pycache__/router.cpython-313.pyc` |

**Keep:** the raw stats feed, `modules/services/status-pages.nix` (node exporter 9100, journal gateway 19531), because n8n uses it; Podman, because Crawl4AI needs it.

**Not touched:** Minty's Qwen Code, its port 4170 and `qwen-mcp`; Cursor, agy, KDE Connect, Discord, Spotify, Chrome, RustDesk, Plasma, OpenLogi; n8n and its export, Immich, Vaultwarden, ntfy, SearXNG, Crawl4AI, FreshRSS; the whole media set; every Cassini feature.

**Leftovers to list for the owner, not delete:** the cut status tools' data under `/var/lib`, the n8n "ask-homelab" workflow, `~/.config/homelab-ask-bot`.

Things that break if missed:

- `plasma.nix` and `kdeconnect.nix` read `my.desktop.cinnamon.enable`.
- `checks/whats-running.nix` (the VM test) uses `uptime-kuma.nix` as its sample service. It needs another one.
- `modules/network/tailscale.nix`: move 3000, 3001, 3100, 9090 and 9443 into `retiredPortsExplicit`, because tailscaled keeps a route until it is turned off.
- `secrets/secrets.nix` and `secrets/grafana-secret-key.age` are only for Grafana.
- `homepage.nix` has an icon list; drop the icons nothing uses.
- `.gitignore` already covers `__pycache__/`; the one file was committed anyway.

### What reads Prometheus, Loki and port 8094

From the repo only. The live n8n workflows have **not** been checked.

- **Prometheus 9090:** Grafana (data source), its Homepage card and its Tailscale route. It scrapes the node exporter, which is defined in `status-pages.nix`, not in `prometheus.nix`, so nothing has to move.
- **Loki 3100:** Fluent Bit writes to it, Grafana reads it, plus its Homepage card and Tailscale route.
- **8094:** only nixctl-bridge listens there. `jarvis-hub.nix` mentions it in a comment only. Its caller, a Discord operator, is not in this repo.
- `agent-skills/skills/monitoring-alerts`, `desktop-core`, `desktop-ai-services` and several guides point readers at these tools.
- **Done (stage 1):** the live n8n workflows that mention 9090, 3100, 8094, 3000, 3001 or 9000 are all inactive.

### State of the alert work (on this branch)

Done:

- `whats_running.py alert`: a third unit, `whats-running-alert`, as a throwaway user with no rights. Once a minute it asks 22 addresses and reads which units crashed. Something wrong three looks in a row is told once on the ntfy topic `uptime`, with priority 4. Recovery is told once with priority 2 (no sound). Nothing counts as down for 5 minutes after a boot. An alert that can't be sent is tried again. What was told survives restarts.
- Hub option `my.services.whats-running.checks`: each module adds its own address, matching the status addresses Homepage uses. The two Pi-hole checks are in `hosts/nixos/default.nix`.
- A crash and a silent address of the same service count as one problem. A service stopped on purpose is red on the page but isn't told, unless it has an address that stops answering. `n8n-export` is ignored because it tells the phone itself.
- The page marks a service that runs but doesn't answer, and shows whether the alerts are alive.
- At start the unit asks ntfy who its token belongs to and logs the answer. That proves the sign-in without sending a message.

Tested (built in the Nix sandbox: `nix build .#checks.x86_64-linux.whats-running-unit`): 34 rule tests, then the whole path through a real ntfy 2.26.0 with a publish-only user and a separate reader standing in for the phone:

```text
Ran 34 tests in 0.013s
OK
PHONE: {"title": "Sonarr is down", "message": "Sonarr: no answer (connection refused)", "priority": 4, ...}
PHONE: {"title": "n8n is down", "message": "n8n: crashed", "priority": 4, ...}
PHONE: {"title": "2 things are back", "message": "n8n: was down for 1 min\nSonarr: was down for 1 min", "priority": 2, ...}
ntfy sign-in works, as user 'apps'
alert path: OK
```

The desktop system and the VM test evaluate. `nixfmt --check` and `deadnix` pass.

Stage 1, done (Dec 21, 2026). Split in two on Riley's pick, so the alerts are proven live before Kuma goes: 1a the alerts, then the drill, then 1b the cuts.

- `statix` passes: the three units are under one `systemd.services`; the built system was identical.
- The alerter gets only the `apps_token` line (root `ExecStartPre`, file mode 0400, its own user), not the phone password (Riley's pick).
- The VM test runs `whats-running-alert` in its real sandbox, with a stand-in Pi and a real ntfy, and no longer uses Uptime Kuma. The full system builds.
- All 22 addresses answered without an error on the desktop, checked with the alerter's own probe; every redirect stays on the same host.
- Kuma's live monitors and the n8n workflows were read with a one-time unit (#151, fixed in #152; Riley's pick, report private to Riley). Every Kuma monitor is covered by an alert check. The workflows that use the cut ports are all inactive; they are on Riley's leftovers list. Kuma checked page content in places; the new checks only check that the page answers. By design not covered: the whole desktop off, ntfy down, Minty, a hang with no address.
- 1a (#153): the alerts, their docs, and the one-time read unit removed. #154: container checks let through the address filter, after a false "Crawl4AI is down" on the first deploy. 1b: the cuts with the guides, README, skills and `nix-agent.md`.
- Drill (Riley's yes), Dec 21 2026 after #154: `cassini-reranker` stopped without a password; "down" was sent after three looks, "back" (quiet) a minute after the start. Then 1b.

## Stage 2: ten folders by purpose

A pure move, after the cuts:

| Folder | Modules |
|---|---|
| `media` (11) | bazarr, cleanuparr, jellyfin, lidarr, lidarr-drive, media, prowlarr, qbittorrent, radarr, seerr, sonarr |
| `cassini` (8) | jarvis-hub, jarvis-voice, cassini-knowledge, cassini-data, cassini-signing-key, cassini-release, message-router, minicpm-ocr |
| `monitoring` (3) | homepage, whats-running, status-pages |
| `apps` (6) | immich, freshrss, vaultwarden, n8n, n8n-export, ntfy |
| `agents` (4) | claude-remote, crawl4ai, searxng, agent-access |
| `dev` (5) | android-testing, shell, github-runner, ledger-rush-signing-key, ledger-rush-release |
| `desktop` (5) | plasma, chrome, kdeconnect, rustdesk, openlogi |
| `network` (6) | dnsproxy, firewall, networkmanager, openssh, pia, tailscale (unchanged) |
| `system` (13) | boot, comin, deploy-report, home, nix, nixctl, overlays, settings, system, users, disks, nvidia, podman |
| `gaming` (1) | rust-server |

Files that belong to a module (certificates, patches, scripts, guides) move with it.

- `nixctl` maps `modules/GROUP/NAME.nix` to `my.GROUP.NAME`, so options, the on/off list, `nixctl` and its tests change together.
- `tools/nixctl.sh` treats `modules/core/*` as always on (`cmd_map`, near line 426) and refuses `core/*` in `cmd_new`. In `system` some modules are always on and some have a switch (disks, nvidia, podman), so decide by whether the module has an enable option, not by folder.
- `agent/nixos-managing/SKILL.md` embeds a copy of `nixctl.sh` with its checksum. Update both.
- About 107 files mention `modules/` paths: docs, skills, workflows, checks, comments, relative paths to `secrets/` and `docs/`.

**Check:** record the system derivation before and after and compare them (`nix-diff`, or `cfgdiff.sh` from the skill). A pure move must not change the built system. Explain every difference: `/etc/whats-running.json` holds module paths and will change.

Stage 2, done (Dec 21, 2026): 62 modules in the ten folders as listed, files moving with their module. `nixctl` names a module by `GROUP/NAME` (also for `GROUP/NAME/NAME.nix`), decides on/off/always by whether it declares an enable option, keeps `system/` for Claude in `nixctl new`, and the audit flags options not at the module's own path. The skill's embedded `nixctl.sh` (already 87 lines behind before this stage) now matches `tools/nixctl.sh` with its new checksum. Two path-is-name fixes on the way: `my.apps.n8n.export` became `my.apps.n8n-export`, and MiniCPM-OCR's settings in the host file are one line each, so `nixctl map` sees it as on. Built system against the stage 1b one: no package changes; only `/etc/whats-running.json` (module paths), the polkit rule's "Written by" comment, `nixctl`, and the order of tmpfiles lines and of the package list (contents identical), plus the store hashes those feed. Files copied into the store (the router's code and data, jarvis-voice's `server.py`) keep their old path comments so the router doesn't retrain.

## Stage 3: one file per service

Move each service's Tailscale route and Homepage card into its own module, with the hub pattern. The on/off list in `hosts/nixos/default.nix` stays. The hub keeps retired ports, the public passkey file route, and cards for things that aren't desktop modules (Minty, the Pi, GitHub).

**Check:** compare the generated Serve script (ports and targets) and the Homepage services file before and after. They must match apart from the stage 1 cuts, including the order of groups and cards.

Stage 3, done (Dec 21, 2026): each desktop service's route is `my.network.tailscale.routes = lib.mkOrder N [ { port; on = cfg.enable; } ]` in its own module, outside its `mkIf` (so a module that is off still turns its route off), and its card is `my.monitoring.homepage.cards.GROUP = lib.mkOrder N [ ... ]`. The hubs keep the retired ports, Funnel, the group order and the cards for Minty, the Pi and GitHub; Homepage copies whichever icons the cards use. Checked: the Homepage services file is byte-identical and the Serve script is the same store path as before; the only other change is the Homepage package (its icon list order), whose files are identical apart from Next.js build output. With a module turned off, its route becomes `serve off` and its card disappears.

## Stage 4: jarvis becomes cassini

Full rename on the desktop: files, switches, units, guides, the Postgres database and role `jarvis`, the user, data folders (such as `/var/lib/jarvis-voice-tts`), settings, `agent-access`'s unit list and database name, workflows and skills. The phone app's inner code is out of scope.

- The Cassini backend reads about 34 `JARVIS_*` settings, so it needs a matching pull request in the Cassini repo. Plan the order so the two never disagree, for example a backend that accepts both names first, then the desktop switch, then dropping the old names. The hub's source is pinned here by commit.
- `cassini-*` names already exist (units, a Postgres tablespace, folders). Check for clashes before choosing each new name.
- Cassini may be down briefly.

**The database, in this order.** There is no backup of it today.

1. Stop everything that writes to it. Take a full copy (`pg_dump` custom format, plus roles) into a root-only folder.
2. Restore that copy into a scratch database. Compare the table list and exact row counts with the original. Stop if anything differs.
3. Rename the database and the role, move the folders, start the services.
4. Compare tables and row counts again, and check the hub's health address.
5. Drop only the scratch database. Keep the copy.

Write the way back in the pull request: the commands that restore the copy under the old names, and the commit to revert to.

Stage 4, done (Dec 21-22, 2026); the move worked on the first try. Riley's picks: units `cassini-hub` and `cassini-voice`, users `cassini` (uid 970, as jarvis) and `cassini-voice` (uid 972, as jarvis-voice), database and role `cassini`, folder `/var/lib/cassini-voice`, settings `CASSINI_*`; the router's training examples keep "jarvis"; `/var/lib/jarvis-voice` and `/var/lib/jarvis-voice-samples` join stage 5. Order: Cassini #60 (both names, merged) -> this Nix-forge PR (pin #60, rename, one-time `cassini/cassini-move`) -> Cassini #61 dropping the JARVIS_ names (merged) -> a Nix-forge PR pinning that and removing `cassini-move` (the copy stays).

## Stage 5: deletes, last

Exactly three things, for good:

1. Leftover `/var/lib` folders of Homarr, Homelable, Netdata, Open Terminal, Docker, the old research database and the old login screen.
2. The uv and pip caches.
3. The spare Postgres database `information`.

- First list the exact paths and sizes and check that nothing uses each one: no unit, no open files, no mount, no reference in this repo. Check again right before deleting.
- **Stop rule:** if the research database or `information` holds any real data, stop. Show the owner what is there and wait for an answer. Gather that without deleting anything, before the delete is merged, and keep it out of public logs.
- The Videos folder stays. Delete nothing else.

Stage 5 (Dec 22, 2026): listed and checked first. `information` held no rows but its schema version. The old research database held rows, so the stop rule applied; the owner was shown and said to delete it. The one-time unit `system/restructure-deletes` checks again and deletes; a later pull request removes it. `/var/lib/jarvis-voice` was already gone.

## At the end

Check the running desktop against every pick above, remove the one-time units and this file.
