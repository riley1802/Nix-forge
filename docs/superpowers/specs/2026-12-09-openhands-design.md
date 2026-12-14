# OpenHands: design

Status: PLANNED (Dec 13, 2026). Nothing is built. Riley agreed this design on Dec 9, put it on hold, and on Dec 13 chose to build it ("either commit or dont do it at all"). The Dec 9 file was never committed; this is that design rewritten, plus what was checked on Dec 13.

Plan: [../plans/2026-12-13-openhands.md](../plans/2026-12-13-openhands.md)

## Goal
OpenHands replaces Qwen Code as Riley's agent, day and night, using his own models on Minty. It must be watchable, readable afterwards, and open to him taking over mid-task.

## Done means (Riley approved, Dec 13)
1. Two OpenHands copies on the desktop using Qwen4: a day one that asks before acting and a night one that doesn't.
2. Minty starts the night run automatically.
3. Reachable only over Tailscale, a limited GitHub token, and no way to push to the main branches.
4. A real night run on his machines opens a working pull request.
5. Guides are written, then Qwen Code is removed, after asking Riley first.

## Design
Two instances of one module, `my.services.openhands`, each running Agent Canvas (web page + agent server) in a Podman container with the agent running inside it. No container socket is mounted.

| | Day | Night |
|---|---|---|
| Purpose | Interactive development | Overnight build agent |
| Approval | Asks before actions the model rates high-risk | Runs unattended; the container is the boundary |
| Started by | Riley, in the web page | The night script, through the agent server API |
| Folders | Its own folder of clones (`~/agent-projects`) | Only the night's work folders |
| GitHub | Read-only token; opens PRs through the PR helper | None inside the container; the night script holds the token |
| Port | 8100 | 8101 |

- Model: `openai/qwen4-35b-a3b-ista-iq3xxs-q8t-256k` at `https://rileys-minty.taile9f484.ts.net:8090/v1`. Keys are read from files, never put in the Nix store.
- Reports: Qwen3.6 writes them, as today.
- Minty wakes at 2 AM, waits until idle, then tells the desktop over the tailnet (decided Dec 9). The desktop runs the night.
- Carried over from the current agent: PR feedback first, then `overnight` issues, Cassini's plan, the hunt; `overnight-found` issues; report comments; ntfy on failure; stop at 8 AM; 2 hours per task; the repetition guard; phone tests.
- Not changing: PolyStrata and its models, opencode on Minty.

### Who touches GitHub (changed from Dec 9; Riley's choice, Dec 13)
Dec 9 gave the night agent a limited token and relied on branch protection. Checked on Dec 13:
- `main` and `staging` in Nix-forge have no protection and no rulesets.
- A token's permissions are per repository, not per branch. An agent that can push its branch can push `main`, and Comin deploys `main` within a minute.
- Protecting `main` with "require a pull request" would also block CI's own promote push as it is set up now.
- Pull requests made with Riley's token are his own, and GitHub does not let an author approve, so "require a review" cannot separate the agent from him.

So the night **script** holds the token. The agent commits locally; the script fetches the commits into its own clean clone, refuses protected paths, pushes only `overnight/` branches and opens the PR.

The agent cannot see the PR's checks, so the script does: it waits for them, hands failed logs back to the agent and pushes the fix, at most twice per task. The token gets one extra read-only permission (Actions) for this.

Riley weighed the other design (the agent holding its own GitHub App key) and passed on it: more parts to maintain, GitHub Pro needed, and a rework of the step that updates `main`.

### Day copy: the PR helper (Riley's choice, Dec 13)
GitHub has no "open PRs only" permission: the access that pushes a branch can also push `main` or merge. So the day agent holds a read-only token and asks a small service on the desktop to open the PR. The service uses the night script's publish code and write token, pushes only `agent/` branches, refuses the same protected paths, and never merges.

### Long runs: compaction and waiting
- Every model setting carries a 30-minute reply timeout and a 200,000-token history limit, so old history is summarised before the 262,144-token context is full.
- Backstop, in case OpenHands' token estimate runs low: when PolyStrata says the context is full, the night script (and a small timer for the day copy) condenses the conversation and resumes it, at most 3 times.
- The terminal tool waits 10 minutes of silence before handing control back.

## Checked on Dec 13 (in the cloud, not on his machines)
Agent server 1.69.0 (the version inside Agent Canvas 1.54.0), with a stand-in model:
- An API-started conversation with `NeverConfirm` ran to `finished` and wrote its file.
- The same with `AlwaysConfirm` stopped at `waiting_for_confirmation` and wrote nothing.
- A request without the session key got 401.
- `PATCH /api/settings` sets model, base URL, key and confirmation mode; the key is not stored as plain text.
- `repetition_penalty` and `penalty_last_n` reach the model request through `litellm_extra_body`. No temperature or top-p is sent.
- Baseline prompt: about 25,000 characters (system prompt and 3 tools), before repo rules, skills and phone tools.
- A condenser block in the request is accepted.
- Compaction: with a low limit, a 10-command run was summarised 5 times and finished.
- PolyStrata's "request exceeds the context window" reply is **not** recognised by OpenHands: the run ends in an error. With the limit set below the context, the same run compacted early and never met that reply. (Reply text copied from PolyStrata's source at 88dcc0a; the server itself was not run.)
- From the same settings code: without a `max_input_tokens` value, the day copy gets no token limit at all, only a 240-event one.
- Waiting on a silent command with the default 30 s hand-back ended the run as "stuck" after about 150 s. With `no_change_timeout_seconds: 600`, a 190 s silent command finished.
- A reply slower than the timeout ends in `LLMTimeoutError`. The default timeout is 300 s.
- Backstop: after PolyStrata's context-full error, `POST /api/conversations/{id}/condense` then `/run` carried the stand-in run to the end (two rounds).
- From source: out of the box Agent Canvas does **not** ask before acting (`confirmation_mode: false`). With it on and the default analyzer it asks only for actions the model itself rates high-risk.

## Not yet verified (the plan tests each)
1. The container reaching PolyStrata on Minty.
2. The image under Podman, and its user id.
3. Qwen4 holding up under OpenHands on a real task.
4. Phone tools attached to OpenHands.
5. Which repo checks the container can run (Nix, Java and Android tools may be missing).
6. That Actions read on the token is enough to list a PR's runs and download their logs.

## Decided with Riley, Dec 13
- The night script holds the write token.
- The day copy asks before actions the model rates high-risk. (First picked as every action; changed the same day after trying it, because answering each one took too much attention.)
- The day copy reads GitHub with a read-only token and opens PRs through the PR helper.
- Ports 8100/8101, Qwen4 256K, 2 hours per task, stop at 8 AM, 2 check-fix rounds, wait up to 60 minutes for checks.
- Day projects folder `/home/rileyt/agent-projects`, holding its own clones; the day agent reads Nix-forge and Cassini. (First picked as `/home/rileyt/projects`; changed the same day, because a git hook the agent writes there would run as Riley on the desktop.)
- It must compact well and not time out the way the Qwen Code nights did.
- Compact at 200,000 tokens (not 150,000).
