# OpenHands Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace Qwen Code with OpenHands: a day copy Riley drives and a night copy that opens pull requests while he sleeps.

**Architecture:** One NixOS module runs two Agent Canvas containers on the desktop. The night script (ported from `minty/overnight-agent/`) runs on the desktop, drives the night copy through its API, and, with the day PR helper, is all that writes to GitHub. Minty only decides when to start.

**Tech Stack:** NixOS 26.05, Podman `oci-containers`, Agent Canvas 1.54.0 (agent server 1.69.0), bash, Python 3 standard library, Tailscale Serve, PolyStrata.

**Spec:** [../specs/2026-12-09-openhands-design.md](../specs/2026-12-09-openhands-design.md)

## Global Constraints
- Image: `ghcr.io/openhands/agent-canvas:1.54.0@sha256:c7ef232b8084c18e211969e050ea32c5345312c65291731330b2845bda7054c4`.
- Publish on `127.0.0.1` only; Tailscale Serve for the tailnet. No container socket, no `--privileged`, no host network.
- Model `openai/qwen4-35b-a3b-ista-iq3xxs-q8t-256k`; base URL `https://rileys-minty.taile9f484.ts.net:8090/v1`; reports `qwen3.6-35b-a3b-ud-q3_k_m`.
- Every LLM object (day, night, condenser) has `timeout` 1800 and `max_input_tokens` 200000. PolyStrata's context-full reply is not recognised by OpenHands, so history must be condensed before it happens. Riley chose 200000; do not change it without asking him.
- The terminal tool has `params: {"no_change_timeout_seconds": 600}`. With the default 30, waiting on a silent build ends the run as `stuck`.
- Secrets live in root- or service-only files, never in git or the Nix store, and are never printed to logs.
- Root work uses `pkexec`, never `sudo`. Change the desktop only through Nix-forge.
- PRs go into `staging`, never `main`. Every change that adds a tailnet service updates its Homepage card.
- Every service gets a short `docs/master-user-guide.md` section and a full guide in `docs/guides/`, in the same PR.
- Riley's manual steps: merge, paste two GitHub tokens (night write, day read-only), paste one public key, type one key into the web page.
- `modules/default.nix` imports every `.nix` file except ones named `default.nix`, so no module here may be called that.
- Read `nix-agent.md` first. Check an option with `nixctl option NAME` before writing it.

## Review Focus
1. Minty asleep or PolyStrata down mid-night: one ntfy alert, a report, nothing half-pushed (Task 3).
2. Riley's day chat holding PolyStrata at 2 AM: the night waits instead of erroring (Task 3).
3. A long task nearing 262,144 tokens, or an estimate that runs low: condensed and resumed, not crashed (Tasks 2 and 3).
4. Riley merges during a night and Comin switches: the running night is not restarted (Task 4).
5. Hooks or git config planted in a work folder: never run on the host (Task 3).

## Pull requests
| PR | Tasks | Leaves you with |
|---|---|---|
| 1 | 1, 2 | A working day copy |
| 2 | 3 to 6, with 4b | The night run on OpenHands, the day PR helper, guides written |
| 3 | 8 (after Task 7 passes and Riley says yes) | Qwen Code gone |

---

### Task 1: The two containers

**Files:**
- Create: `modules/services/openhands/openhands.nix`
- Modify: `modules/network/tailscale.nix` (routes), `modules/services/homepage.nix` (two cards), `hosts/nixos/default.nix`

**Interfaces:**
- Produces: options `my.services.openhands.{enable, day.port = 8100, day.projectsDir = "/home/rileyt/agent-projects", night.port = 8101}`; units `podman-openhands-day.service`, `podman-openhands-night.service`; host system user `openhands` whose uid equals the image's; `/var/lib/openhands/{day,night}/env` holding `LOCAL_BACKEND_API_KEY` and `OH_SECRET_KEY`; night work folders in `/var/lib/openhands/night/work`.

- [ ] **Step 1: Get the image's uid.** Run `podman run --rm --entrypoint id <image>` (needs the podman group). Record `uid=` and use it for the host user. If the uid is taken on the host, stop and report.
- [ ] **Step 2: Write the module** on the pattern of `modules/services/crawl4ai.nix` (digest pin, `preStart` makes the env file once, `requires = [ "podman.socket" ]`). Container port 8000. Env: `AGENT_CANVAS_DISABLE_TELEMETRY=1`, `OH_ENABLE_VSCODE=false`. Do not set `AGENT_CANVAS_ALLOW_LAN_SESSION_KEY`. Volumes: named volume `openhands-<instance>-data:/home/openhands/.openhands`; `/projects` is `projectsDir` (day) or the night work folder. Give `projectsDir` default ACLs so both `rileyt` and `openhands` can write. Night container: `systemd.services.<unit>.restartIfChanged = false`.
- [ ] **Step 3: Add Serve routes 8100 and 8101** and one Homepage card each ("OpenHands", "OpenHands Night"), group AI, with `siteMonitor` on the loopback port; add both to the services table in `docs/guides/homepage.md`.
- [ ] **Step 4: Check.** `nix flake check` and the PR check are green.
- [ ] **Step 5: Check after deploy.** `curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8100/canvas/` prints `200`; `curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8100/api/conversations/search` prints `401` (same for 8101); `ss -ltn` shows 8100 and 8101 on `127.0.0.1` and the tailnet address only. Point each Homepage `siteMonitor` at a path that returned 200.
- [ ] **Step 6: Commit** `services/openhands: day and night containers`.

### Task 2: Model, keys and the day copy's approval

**Files:**
- Modify: `modules/services/openhands/openhands.nix`
- Create: `modules/services/openhands/configure.py`

**Interfaces:**
- Produces: command `openhands-keys` (run with `pkexec`); `/var/lib/openhands/polystrata.key` (owner `openhands`, mode 600); oneshot `openhands-day-configure.service`.

- [ ] **Step 1: Test the path to Minty.** `pkexec podman exec openhands-day curl -sS -m 20 https://rileys-minty.taile9f484.ts.net:8090/health`. If the name fails to resolve, add `--add-host=rileys-minty.taile9f484.ts.net:100.117.150.108` to both containers. If it then times out, use a socket-proxy bridge on the Podman interface as `modules/services/nod.nix` does.
- [ ] **Step 2: Write `openhands-keys`** (pattern: `homepage-keys`). It copies the PolyStrata key itself: `runuser -u rileyt -- ssh laptop cat .config/polystrata/api-key` into the key file, without printing it.
- [ ] **Step 3: Write `configure.py`.** It waits for the day server, then `PATCH /api/settings` with header `X-Session-API-Key`:

```json
{"agent_settings_diff": {"llm": {"model": "<model>", "base_url": "<base url>", "api_key": "<from file>", "timeout": 1800, "max_input_tokens": 200000},
                          "tools": [{"name": "terminal", "params": {"no_change_timeout_seconds": 600}}, {"name": "file_editor"}]},
 "conversation_settings_diff": {"confirmation_mode": true, "security_analyzer": "none"}}
```

`confirmation_mode: true` with analyzer `none` is "ask before every action"; with `llm` it asks only for high-risk ones. Riley switched to `llm` on Dec 13 after trying it. The unit exits non-zero unless a `GET` shows both values, the token limit and the tool list.
- [ ] **Step 4: Check.** In the day web page ask "run `ls /projects`". It must show an approval prompt and run nothing until approved. Then approve and see the listing.
- [ ] **Step 4b: Check long waits.** Ask it to run `sleep 200; echo done` and approve. It must report `done`, not "stuck". If the web page ignores the saved tool list, stop and ask Riley.
- [ ] **Step 4c: Backstop for a full context.** Create `modules/services/openhands/recover.py` and a one-minute timer: for day conversations in `error` whose error detail contains `exceeds the context window`, send `condense` then `run`, at most 3 times each (count kept in the service's state directory). Approval stays on, so a resumed chat still asks before acting. Add a stand-in check: a matching error is condensed and resumed; any other error is left alone.
- [ ] **Step 5: Write** the day part of `docs/guides/openhands.md` and the master-user-guide section: open it, enter the key (`pkexec grep LOCAL /var/lib/openhands/day/env`), start, stop, logs.
- [ ] **Step 6: Commit** and open PR 1.

### Task 3: The night script, tested against stand-ins

**Files:**
- Create: `modules/services/openhands/overnight/{overnight.sh,oh_run.py,prompts/}` (ported from `minty/overnight-agent/`), `checks/openhands-overnight.nix`
- Modify: `flake.nix` (one `checks` entry)

**Interfaces:**
- Produces: `oh_run.py --url --key-file --llm-key-file --model --workdir --prompt-file --budget SECONDS --grace SECONDS --result PATH`, exit `0` finished, `55` out of time, `1` anything else; it writes the conversation id and last status as JSON on stdout.
- Shell functions: `fresh_clone repo branch base`, `collect_branch repo branch`, `protected_paths_changed repo base branch`, `publish repo branch prfile`, `wait_for_checks repo sha` (prints `passed`, `failed`, `running` or `none`), `failed_logs repo sha outfile`.
- The agent leaves `.overnight/result.md` (as today, without `pr:`), `.overnight/pr.md` (line 1 title, rest body) and `.overnight/found/*.md` (line 1 title, rest body).

`oh_run.py` sends `POST /api/conversations`:

```json
{"agent": {"kind": "Agent",
   "llm": {"model": "<model>", "base_url": "<base url>", "api_key": "<key>", "timeout": 1800, "max_input_tokens": 200000,
           "litellm_extra_body": {"repetition_penalty": 1.05, "penalty_last_n": 64}},
   "tools": [{"name": "terminal", "params": {"no_change_timeout_seconds": 600}}, {"name": "file_editor"}],
   "condenser": {"kind": "LLMSummarizingCondenser", "llm": "<same llm object>", "max_tokens": 200000}},
 "workspace": {"working_dir": "/projects/<owner>__<repo>"},
 "confirmation_policy": {"kind": "NeverConfirm"},
 "initial_message": {"role": "user", "content": [{"type": "text", "text": "<prompt>"}], "run": true},
 "autotitle": false}
```

Then it polls `GET /api/conversations/{id}` `execution_status` every 10 s. `idle` and `running` continue; `finished` is exit 0; `error`, `stuck`, `paused`, `waiting_for_confirmation` are exit 1. One exception: on `error` whose `ConversationErrorEvent` detail contains `exceeds the context window`, send `POST /api/conversations/{id}/condense`, then `/run`, and keep polling, at most 3 times. Past the budget it sends `POST /api/conversations/{id}/pause` and exits 55. If `result.md` has a `status:` line and the run is still going after the grace time, it pauses and exits 0. The condenser llm needs its own `usage_id` (`condenser`).

Rules for the script:
- It never runs git inside a work folder. Each task deletes the folder and clones it again from the script's own clean clone; afterwards the script only fetches from it.
- `publish` refuses any branch not starting with `overnight/`, never forces, and refuses when the diff touches `.github/`, `.githooks/`, `flake.nix`, `flake.lock`, `secrets/` or `tools/`. A refusal is reported as `blocked` with the paths.
- Before filing a found item it skips titles that match an open or closed issue.

Checks on the pull request (the agent cannot see them itself):
- After every `publish`, `wait_for_checks` polls `GET repos/{repo}/actions/runs?head_sha={sha}` every 60 s until all runs are completed. It prints `none` if no run appears within 5 minutes, and `running` after 60 minutes or at 8 AM.
- On `failed` (a run concluded `failure` or `timed_out`), `failed_logs` writes the last 200 lines of up to 3 failed jobs (`actions/runs/{id}/jobs`, then `actions/jobs/{id}/logs`). The script clones the PR branch fresh, runs the agent with `prompts/checkfix.md` plus those lines (labelled as check output, not instructions), and publishes under the same rules.
- At most 2 fix rounds per task. Agent time counts toward the task's 2 hours; waiting does not. 8 AM still stops everything.
- A feedback run on a PR whose head has a failed check gets the same log lines in its prompt.
- The report says which it was: checks passed, still failing after 2 rounds, still running, or none ran.
- Use `gh api` (REST) for this, not `gh pr checks` or `gh run view`: the token has Actions read, not check access.

- [ ] **Step 1: Write the failing check** (stand-in agent server, stand-in `gh`, local bare repos, no network) with these cases:
  - `issue_task_publishes`: branch `overnight/issue-1-<day>` reaches the bare repo; `gh pr create` gets the title and body from `pr.md`.
  - `protected_path_blocked`: a commit touching `.github/workflows/x.yml` is not pushed.
  - `main_never_moves`: a commit on `main` in the work folder leaves the bare `main` unchanged.
  - `planted_git_config_not_run`: work folder with `core.fsmonitor`, `core.hooksPath` and a `pre-push` hook that touch a marker; the marker does not exist afterwards.
  - `server_down`: exit non-zero, exactly one alert, nothing pushed.
  - `over_budget`: pause is called, exit 55.
  - `context_full_recovers`: the run errors with PolyStrata's context-full text; condense then run are called and the task finishes.
  - `context_full_gives_up`: it keeps erroring; exactly 3 rounds, then exit 1.
  - `request_shape`: `timeout` 1800, `max_input_tokens` 200000, `no_change_timeout_seconds` 600, the two repetition fields, a condenser and `NeverConfirm` are in the request.
  - `feedback_run`: a PR with a new comment is cloned from its own branch and pushed back to it.
  - `red_check_is_fixed`: the first head fails, the second passes; the agent runs twice, the second prompt holds the failed log lines, the report says passed.
  - `red_check_gives_up`: every head fails; exactly 2 fix rounds, the report says still failing.
  - `checks_still_running`: runs never complete; no fix round, the report says still running.
  - `no_checks`: no run appears; no fix round, the report says none ran.
- [ ] **Step 2: Run it.** `nix build .#checks.x86_64-linux.openhands-overnight -L` fails because the script does not exist.
- [ ] **Step 3: Port the script.** Keep the current task order, limits and report flow; replace the `qwen -p` block in `run_task` with `oh_run.py`, and move push, PR and issue filing into the script.
- [ ] **Step 4: Run the check** until it passes.
- [ ] **Step 5: Commit** `services/openhands: night script`.

### Task 4: GitHub token and Minty's start signal

**Files:**
- Modify: `modules/services/openhands/openhands.nix`, `hosts/nixos/default.nix`, `minty/overnight-agent/{install.sh,overnight-agent-wake.sh,systemd/}`
- Create: `minty/overnight-agent/overnight-trigger.sh`

**Interfaces:**
- Produces: `openhands-overnight.service` (runs Task 3's script as `openhands`, `restartIfChanged = false`), `openhands-overnight.path` watching `/var/lib/openhands/trigger/start`; forced command `overnight-gate` accepting exactly `start` or `status` (`running` or `done`); option `my.services.openhands.overnight.triggerKeys` (pattern: `remoteAgentKeys` in `modules/dev/android-testing.nix`).

- [ ] **Step 1: Extend `openhands-keys`** to take the GitHub token: it waits for input first, then Riley copies and pastes. Token: fine-grained, name `openhands-overnight`, description "Night script: push overnight/ branches, open PRs, file issues, read check results", repos Nix-forge and Cassini, Contents, Pull requests and Issues read and write, Actions read, nothing else (no Workflows, no Administration). It copies the ntfy `apps_token` from `/run/agenix/ntfy-passwords`.
- [ ] **Step 2: Write the units and `overnight-gate`.**
- [ ] **Step 3: Move the idle wait to `overnight-trigger.sh`.** It runs `ssh ... start`, then `status` every 60 s until `done`, so the existing sleep lock keeps Minty awake. `install.sh` makes `~/.ssh/overnight-start`, prints the public key, and disables the old Qwen run.
- [ ] **Step 4: Check.** From Minty, `ssh -i ~/.ssh/overnight-start rileyt@nixos.taile9f484.ts.net status` prints `done`; the same with `whoami` is refused.
- [ ] **Step 5: Check.** `systemctl show openhands-overnight -p User` prints `openhands`; `overnight.sh --check` lists the open `overnight` issues and runs nothing.
- [ ] **Step 6: Check.** `grep X-RestartIfChanged=false /etc/systemd/system/openhands-overnight.service /etc/systemd/system/podman-openhands-night.service` prints both, so a merge during the night does not restart the run.
- [ ] **Step 7: Commit.**

Undo for this task: on Minty, check out the previous commit and run its `install.sh`.

### Task 4b: The day PR helper

**Files:**
- Modify: `modules/services/openhands/openhands.nix`, `checks/openhands-overnight.nix`
- Create: `modules/services/openhands/overnight/pr-helper.sh`

**Interfaces:**
- Consumes: Task 3's `collect_branch`, `protected_paths_changed`, `publish` (give `publish` the allowed branch prefix as an argument) and Task 4's write token.
- Produces: `openhands-pr-helper.service` and `.path` (runs as `openhands`). Request file `<projectsDir>/.pr-requests/<name>.md`: line 1 repo folder, line 2 branch, line 3 title, rest body. Answer in `<name>.result`: the PR URL or why it was refused.

- [ ] **Step 1: Write failing cases:** `helper_opens_pr` (an `agent/x` branch gets a PR against the default branch), `helper_refuses_main`, `helper_refuses_protected_path`, `helper_ignores_planted_hooks`, `helper_refuses_other_repo` (not Nix-forge or Cassini, or a folder outside `projectsDir`).
- [ ] **Step 2: Write the script and units** until they pass. It never merges and never forces.
- [ ] **Step 3: Give the day copy read access.** `openhands-keys` takes a second token the same way (waits, then paste): name `openhands-day-read`, description "Day agent: read repos, issues, PRs and check results", repos Nix-forge and Cassini, Contents, Pull requests, Issues and Actions **read** only. It goes into the day env file as `GH_TOKEN`.
- [ ] **Step 4: Tell the day agent** how to ask for a PR, in the instructions it loads for `/projects`.
- [ ] **Step 5: Check after deploy.** A day chat opens a test PR; `git push` from inside the day container is refused by GitHub.
- [ ] **Step 6: Commit.**

### Task 5: Phone tools in the night copy

**Files:**
- Modify: `modules/services/openhands/openhands.nix`, `oh_run.py`, `modules/dev/android-testing.nix`

Today's night agent tests Cassini on screen, so this is required for parity.

- [ ] **Step 1: Try it first.** In the night container: is `ssh` present, and can it reach the desktop's `android-remote-gate` with its own key over the Podman bridge (port 22 opened on Podman interfaces only)? If either fails, stop and ask Riley before choosing another route.
- [ ] **Step 2: Add `agent.mcp_config`** with the `mobile` and `maestro` servers, same commands as `minty/overnight-agent/qwen-home/settings.json`, and `agent.filter_tools_regex`. It **keeps** names that match, so write a negative lookahead that drops `mobile_uninstall_app`, `mobile_clear_app_data` and the four cloud-device tools and keeps everything else.
- [ ] **Step 3: Check.** A night conversation lists devices; an excluded tool is not in the agent's tool list.
- [ ] **Step 4: Commit.**

### Task 6: Guides and instructions

**Files:**
- Modify: `docs/guides/openhands.md`, `docs/guides/overnight-agent.md`, `docs/guides/homepage.md`, `docs/master-user-guide.md`, `agent-skills/skills/overnight-agent/SKILL.md`, `agent-skills/README.md`, `README.md`, `nix-agent.md`

- [ ] **Step 1: Update the night prompts and skill:** no `push`, no `gh`; write `pr.md` and `found/`.
- [ ] **Step 2: Rewrite the guides** so Riley can run, watch, stop, read and undo both copies without AI help. Each step: task, why, check.
- [ ] **Step 3: Note** that `QWEN.md` and `docs/build-plan/rules.md` in Cassini name Qwen Code; open a separate Cassini PR.
- [ ] **Step 4: Commit** and open PR 2.

### Task 7: The real test (on Riley's machines)

- [ ] **Step 1:** `--check`: preflight ok, tonight's list is right.
- [ ] **Step 2:** Run one small `overnight` issue by hand with the web page open. A PR opens and its checks pass. If they fail, the fix round runs and pushes to the same PR.
- [ ] **Step 3:** Leave one night alone. In the morning: Minty started it, a PR with a report exists, `main` did not move, Minty went back to sleep.
- [ ] **Step 4:** List the repo checks the night container cannot run (it may lack Nix, a JDK or the Android SDK) next to what Minty could, and give Riley that list.
- [ ] **Step 5:** Report minutes per model turn and any repeated-character loop from the transcript.
- [ ] **Step 6: Compaction on Qwen4.** Run one task with the limit lowered to 30000: the transcript shows a summary and the task carries on. Then compare OpenHands' token estimate at that point with PolyStrata's real prompt count. If the real count at a 200000 estimate would pass 240000, keep the limit, show Riley both numbers and ask.
- [ ] **Step 7: Long wait.** A night task with a silent 5-minute command finishes and is not marked `stuck`.

Not done until all seven are complete. A failure here is fixed or rolled back, not left half-working.

### Task 8: Remove Qwen Code

**Stop. Ask Riley before starting.**

**Files:** `modules/dev/qwen-code.nix` and its line in `hosts/nixos/default.nix`, `minty/qwen-serve/`, `minty/qwen-mcp/`, `minty/overnight-agent/qwen-home/`, the old script and prompts, the Qwen Code hooks in `modules/dev/android-testing.nix`, the `~/.qwen` links in `minty/agent-skills/link-skills.sh`, and their guides and guide sections.

- [ ] **Step 1:** `grep -rniE "qwen.?code|qwen-serve|qwen-mcp|\.qwen" --exclude-dir=docs/superpowers .` and remove or update each hit. Qwen models stay.
- [ ] **Step 2:** `nix flake check` passes; list for Riley the one-time cleanup commands on Minty.
- [ ] **Step 3:** Open PR 3.
