# Overnight agent

**Device:** Minty · **Hand-made, files in `minty/overnight-agent/`** · **Last checked:** 2026-12-08

The overnight agent builds and fixes things while you sleep. At 2 AM a timer wakes Minty. Once Minty has been idle for 30 minutes, the agent works through its task list in [Qwen Code](qwen-code.md) with **Qwen4 512K** on [PolyStrata](polystrata.md). Each task ends in a pull request. **Qwen3.6** then reads what happened and posts a short report as a comment on that PR. You merge it, or reply on the PR with what to change, and the agent works on your reply the next night. It never merges and stops starting work at 8 AM.

Problems it notices along the way, and failures it finds in a hunt with spare time, become issues labeled `overnight-found`. They wait for you: add the `overnight` label to one and a later night works on it.

## At a glance
| | |
|---|---|
| Task list | open issues labeled `overnight` in [Nix-forge](https://github.com/riley1802/Nix-forge/issues?q=is%3Aopen+label%3Aovernight) and [Cassini](https://github.com/riley1802/cassini/issues?q=is%3Aopen+label%3Aovernight), oldest first across both. A `Repo: owner/name` line in the issue sends the agent to another repo |
| Its own finds | issues labeled `overnight-found` in the repo where the problem is ([Nix-forge](https://github.com/riley1802/Nix-forge/issues?q=is%3Aopen+label%3Aovernight-found), [Cassini](https://github.com/riley1802/cassini/issues?q=is%3Aopen+label%3Aovernight-found)); they run only after you add `overnight`. No limit per night; it checks open and closed issues first so it doesn't file the same thing twice |
| Spare time | after Cassini's plan, with 30+ min left: a hunt that runs each repo's checks and tests and files what fails. Read-only: no commits, no PRs |
| After the list | the next free piece of Cassini's build plan (`docs/build-plan/` in riley1802/cassini), as long as time is left |
| Order each night | 1. your feedback on its open PRs, 2. issues, 3. Cassini's plan, 4. the hunt |
| Its own skill | `agent-skills/skills/overnight-agent/SKILL.md`: how the agent works and how it files issues. Put into every night prompt, and linked as `~/.qwen/skills/overnight-agent` for daytime Qwen Code |
| When | timer at 2:00 wakes Minty; starts after 30 min with no keyboard or mouse use and no Steam game; stops starting work at 8:00 |
| Per task | at most 2 hours, and never past 8:00 |
| Coding model | `qwen4-35b-a3b-ista-iq3xxs-q8t-512k` (thinking on, the model's default) |
| Report model | `qwen3.6-35b-a3b-ud-q3_k_m` (128K, thinking off) |
| Approvals | Qwen Code's **auto** mode: Qwen4 itself checks each risky command and blocks destructive ones |
| GitHub | Minty's own `gh` sign-in (account riley1802, full access to your repos) |
| Keeping off main | its written rules only (your pick): never push to main, never merge |
| Reports | a comment on the task's PR, or on its issue when there is no PR. Cassini work with no PR goes to the issue "Overnight agent: Cassini plan" |
| Alerts | ntfy topic `overnight`, **only when a task fails** |
| Units | `overnight-agent-wake.timer` and `overnight-agent-wake.service` (system), `overnight-agent.service` (user) |
| Settings | `~/.config/overnight-agent/agent.env` |
| Qwen Code settings | `~/.config/overnight-agent/qwen-home/settings.json` (its own, so daytime `~/.qwen` is untouched; your `QWEN.md` and skills are linked in) |
| Logs | `~/overnight/logs/<date>/` (one `run.log`, plus each task's prompt, output, result and report) |
| Work folders | `~/overnight/work/<owner>__<repo>/` (clones the agent works in) |

## How a night goes
```mermaid
flowchart TD
  T[2:00 timer wakes Minty] --> I{Idle 30 min, or asleep until now?}
  I -- not yet --> W[check every minute] --> S{8:00?}
  S -- no --> I
  S -- yes --> X[no run tonight]
  I -- yes --> P[preflight: gh, PolyStrata, Qwen Code]
  P --> F[your feedback on its open PRs]
  F --> G[overnight issues, oldest first]
  G --> C[Cassini's next free plan piece, while 30+ min left]
  C --> H[hunt: checks and tests in both repos, file what fails, while 30+ min left]
  H --> E[Minty back to sleep if the timer woke it and nobody used it]
```
For each task:
1. A fresh branch from the repo's default branch (`overnight/issue-<n>-<date>` for a Nix-forge issue, `overnight/issue-cassini-<n>-<date>` for a Cassini one, or `overnight/cassini-<date>-<n>`), or the PR's own branch for feedback. The hunt uses a local `overnight/hunt-<date>` branch it never pushes.
2. `qwen -p` with the task, its comments and the rules (`prompts/*.md`). The agent commits, tests, pushes its branch, opens the PR and writes `.overnight/result.md` (status, PR, tests, one question).
   Writing that file is always its last step. If Qwen Code is still running 3 minutes after the file appears (it sometimes doesn't exit after it has answered), the script stops it and counts the task as finished, so a hang can't eat the 2 hours or send a false alert.
3. Qwen3.6 reads that result, the commits, the changed files and the end of the log, and writes the report. If Qwen3.6 doesn't answer, the raw facts are posted instead.
4. The script, not the model, looks up the PR on GitHub and posts the report there.

Each prompt ends with the agent's own skill, so every task knows how the night works and how to file what it finds. At night start the script makes the `overnight` and `overnight-found` labels in both repos if they're missing.

Skipped automatically: an issue that already has an open `overnight/issue-…-<n>-…` PR (your feedback on that PR is the way to change it). A Cassini question identical to the previous one isn't posted twice.

## How it's set up
Files in the repo (`minty/overnight-agent/`), copied into place by `install.sh`:

| Repo file | Installed to | What |
|---|---|---|
| `systemd/overnight-agent-wake.timer` | `/etc/systemd/system/` | 2:00 every day, `WakeSystem=true` (only system timers can wake a sleeping machine) |
| `systemd/overnight-agent-wake.service` | `/etc/systemd/system/` (your user name filled in) | runs `overnight-agent-wake.sh` |
| `overnight-agent-wake.sh` | `/usr/local/lib/overnight-agent/` | notes whether the timer woke Minty, holds a sleep lock (`systemd-inhibit`), starts your user service and waits, then suspends again if it woke Minty and nobody used it |
| `systemd/overnight-agent.service` | `~/.config/systemd/user/` | runs the agent as you |
| `overnight-agent.sh` | `~/.local/lib/overnight-agent/` | the night itself |
| `prompts/` | `~/.local/lib/overnight-agent/prompts/` | `issue.md`, `revision.md`, `cassini.md`, `hunt.md` (what Qwen4 is told), `report.md` (what Qwen3.6 is told) |
| `../../agent-skills/skills/overnight-agent/SKILL.md` | `~/.local/lib/overnight-agent/SKILL.md` (copy), `~/.qwen/skills/overnight-agent` (link) | the agent's own skill |
| `qwen-home/settings.json` | `~/.config/overnight-agent/qwen-home/` | Qwen Code settings for the night (below) |
| `phone-tools.sh` | `~/.local/bin/phone-tools` | the agent's way to the desktop's phone tools (only with `~/.ssh/overnight-phone`) |
| `agent.env.example` | `~/.config/overnight-agent/agent.env` (first install only) | your settings |

`install.sh` also turns on lingering for your user (`loginctl enable-linger`), so your user services run even when you're logged out.

The night's Qwen Code settings:
- One model entry, Qwen4 512K at `http://127.0.0.1:8090/v1` (Minty's own PolyStrata), 30-minute request timeout, key from `POLYSTRATA_API_KEY`, which the script reads from `~/.config/polystrata/api-key`.
- `tools.approvalMode: "auto"`. In a headless run, auto mode hides the shell and `write_file`. A narrow `Bash(…)` allow rule does not bring the shell back (checked Dec 8 with 0.29.6: with `Bash(git status)` the shell was still refused), so the script names both tools with `--allowed-tools run_shell_command,write_file`. That only makes them available: every command still goes through the check unless an allow rule covers it. `Edit(/.overnight/**)` keeps `edit`.
- Phone tests: the `mobile` and `maestro` MCP servers and the `phone-tools` command reach the desktop's Android tools with the phone-tools key (see [Night tests from Minty](android-testing.md#night-tests-from-minty)). Allowed without the check: every `mobile` and `maestro` tool and `Bash(phone-tools *)`. Always refused: `mobile_uninstall_app`, `mobile_clear_app_data` and mobile-mcp's four cloud-device tools.
- Skills: loading one (your skills in `~/.qwen/skills`, linked in) always goes through the check, because in auto mode Qwen Code drops every allow rule for the skill tool on purpose (checked Dec 8 with 0.29.6: `Skill`, `skill`, `Skill(*)` and `Skill(<name>)` were all ignored). So the settings carry an allow hint, `permissions.autoMode.hints.allow`, that tells the check skill loads are fine. Qwen4 still decides; if the check itself fails, that load is refused and the task goes on without that skill. The overnight agent's own guide isn't affected: it's pasted into every prompt.
- The check runs on Qwen4 itself (PolyStrata loads one model at a time, so a separate fast model would mean a swap per command). Its first stage never thinks; time limits are raised to 60 s and 120 s, because the defaults (10 s and 30 s) assume a cloud model. If the check times out or blocks three times in a row, Qwen Code falls back to asking, and with nobody to ask that command doesn't run. The task then ends on its time limit and shows up as failed.
- Usage statistics to Qwen's servers: off.

## Set it up (once, after the merge)
1. **Make the `overnight` ntfy topic.** Why: the phone only gets topics the access list allows. On the desktop:
   ```sh
   cd /etc/nixos && git switch main && git pull && bash tools/ntfy-add-topic.sh overnight
   ```
   It asks for your password once and copies `deploy`'s access to `overnight`. Check: it prints an `added:` line naming `overnight` and `RESULT: secrets/ntfy-auth.age updated`. Then:
   ```sh
   git add secrets/ntfy-auth.age && git commit -m "ntfy: add overnight topic" && git push origin HEAD:ntfy-overnight-topic
   ```
   The repo's pre-push check blocks a hand push to `main` (Comin deploys whatever lands there), so the change goes up on its own branch. Open a PR from `ntfy-overnight-topic` to `staging` (or ask me to) and merge it. The green check on `staging` moves `main`, Comin then switches the desktop, and ntfy restarts with the new access list. Afterwards `git pull` on the desktop.
2. **Subscribe on the phone.** In the ntfy app, add the topic `overnight` on your server, like the others.
3. **Install the idle checker on Minty.** Why: it's how the agent sees 30 minutes without keyboard or mouse.
   ```sh
   pkexec apt install -y xprintidle
   ```
4. **Install the agent on Minty.** Why: copies the files and turns on the 2 AM timer.
   ```sh
   git -C ~/Nix-forge pull && bash ~/Nix-forge/minty/overnight-agent/install.sh
   ```
   Check: it shows `OK   overnight-agent-wake.timer enabled` and ends with `RESULT: installed`. `systemctl list-timers overnight-agent-wake.timer --no-pager` shows the next 02:00.
5. **Give Minty the ntfy token.** Why: failure alerts need the `apps` publishing token.
   1. On Minty, run this. It waits for you to paste:
      ```sh
      mkdir -p ~/.config/overnight-agent && (umask 077; cat > ~/.config/overnight-agent/ntfy-token)
      ```
   2. On the desktop, show the token and copy the `apps_token` value: `pkexec cat /run/agenix/ntfy-passwords`
   3. Paste it into the waiting Minty terminal, press Enter, then Ctrl+D.
   4. Check from Minty (after step 1's deploy):
      ```sh
      curl -fsS -H "Authorization: Bearer $(cat ~/.config/overnight-agent/ntfy-token)" -d "test from Minty" https://nixos.taile9f484.ts.net:2586/overnight
      ```
      The phone shows "test from Minty".
6. **Dry run.** Why: proves gh, PolyStrata and Qwen Code are reachable and shows tonight's list, without running anything.
   ```sh
   ~/.local/lib/overnight-agent/overnight-agent.sh --check
   ```
   Check: `preflight ok` and the open `overnight` issues.

## Use it
- **Give it a task:** tell me in the chat; I write the issue with the `overnight` label. You can also make one yourself on GitHub. Write what to do and what "done" means. For another repo, put `Repo: riley1802/cassini` on its own line.
- **Approve one of its finds:** open the `overnight-found` issue on GitHub (in the app: the issue, then Labels) and tick `overnight`. Leave `overnight-found` on; it shows where the issue came from. The next night works on it with your other issues, oldest first.
- **Turn one down:** close the issue. The agent checks closed issues too, so it won't file the same problem again.
- **Answer its question:** reply on the issue (or on "Overnight agent: Cassini plan"). The next night it reads every comment on the issue before starting again.
- **Ask for changes:** comment on its PR, or leave review comments on lines. The next night it works on everything you wrote since its last report, on the same branch, before any new issue. Its own reports end with "_Overnight agent on Minty,_", which is how it tells them apart from yours.
- **Done with a task:** merge the PR (the issue closes itself through "Closes …#n"), or close the PR and issue.
- **Run now, by hand** (for example to watch a first night): `OVERNIGHT_SKIP_IDLE=1 ~/.local/lib/overnight-agent/overnight-agent.sh`. It does real work and stops at the next 8:00.

## Start, stop
- **Stop tonight's run:** `systemctl --user stop overnight-agent` (Qwen Code is stopped with it; the work folder stays as it was).
- **Turn the timer off:** `pkexec systemctl disable --now overnight-agent-wake.timer`
- **Turn it back on:** `pkexec systemctl enable --now overnight-agent-wake.timer`
- **Next run:** `systemctl list-timers overnight-agent-wake.timer --no-pager`

## Health and logs
- **Last night:** `less ~/overnight/logs/$(date +%F)/run.log`, and each task's `*.report.md`, `*.result.md`, `*.qwen.err`.
- **The units:** `journalctl -u overnight-agent-wake.service -b --no-pager` (root part, including "woke from sleep") and `journalctl --user -u overnight-agent.service --no-pager`.
- **Did the timer wake Minty?** The root part logs `woke from sleep: 1`.

## Change its settings
Edit `~/.config/overnight-agent/agent.env` on Minty; the next run uses it. Every line is optional:

| Setting | Default | What |
|---|---|---|
| `STOP_AT` | `08:00` | stop starting work |
| `IDLE_MINUTES` | `30` | idle time before it starts |
| `TASK_MAX_SECONDS` | `7200` | per task |
| `RESULT_GRACE_SECONDS` | `180` | how long Qwen Code may keep running after writing its result before it's stopped |
| `TASK_REPO`, `TASK_LABEL` | `riley1802/nix-forge`, `overnight` | where the task list lives (Cassini's issues with the same label count too) |
| `FOUND_LABEL` | `overnight-found` | the label on issues it files itself |
| `CASSINI_REPO` | `riley1802/cassini` | the plan it works on after the list |
| `CODE_MODEL`, `REPORT_MODEL` | Qwen4 512K, Qwen3.6 | PolyStrata names |
| `NTFY_TOPIC` | `overnight` | failure alerts |

The 2 AM wake time is in `/etc/systemd/system/overnight-agent-wake.timer` (`OnCalendar=`); change it in the repo and run `install.sh` again. The prompts and Qwen Code settings also come from the repo: change them there, merge, pull on Minty and run `install.sh` again (it never overwrites your `agent.env`).

## Troubleshooting
| Symptom | Likely cause | Check | Fix |
|---|---|---|---|
| Nothing happened overnight, no log folder | timer off, or Minty was shut down (a timer can wake from sleep, not from off) | `systemctl list-timers overnight-agent-wake.timer` | enable the timer; leave Minty asleep, not off |
| `run.log` says "never idle before 08:00" | you were on Minty, or a Steam game stayed open | the log's times | close the game before bed |
| "no user manager" in the wake service log | lingering is off | `loginctl show-user $USER -p Linger` | run `install.sh` again |
| Preflight fails: gh | `gh` signed out | `gh auth status` | `gh auth login` |
| Preflight fails: PolyStrata | PolyStrata stopped | `systemctl --user status polystrata` | `systemctl --user restart polystrata` |
| Preflight fails: qwen not found | nvm's default Node changed | `bash -lc 'nvm ls default'` | `nvm alias default 26` |
| `run.log` says "still running 3 min after writing its result" | Qwen Code didn't exit by itself after it answered; the script stopped it 3 minutes later | the task's `*.qwen.err` | nothing to fix: the task counts as finished if its result says done and its PR is open |
| A task's `*.qwen.json` shows a skill load "declined (non-interactive mode cannot prompt …)" | Qwen4's check failed or blocked that load despite the allow hint | the task's `*.qwen.err` for "classifier" lines | none needed for one night; if it keeps happening, raise `stage1Ms`/`stage2Ms` or reword the hint in `qwen-home/settings.json` |
| Every task ends "hit its time limit" with nothing done | auto mode's check keeps timing out on Qwen4 | the task's `*.qwen.err` for "classifier" lines | raise `stage1Ms`/`stage2Ms` in `qwen-home/settings.json` |
| Report says "Qwen3.6 could not write this report" | Qwen3.6 didn't answer (load failed or busy) | `journalctl --user -u polystrata -n 50` | nothing; the raw facts were posted instead |
| Its finds never run | they lack the `overnight` label | the issue's labels | add `overnight` |
| A hunt files nothing for a repo | that repo's checks can't run on Minty (a tool is missing, for example Nix or the Android SDK) | the `filed:` and `summary:` lines in `hunt-<repo>.result.md` | install the tool if you want those checks; the hunt never installs anything |
| No phone alert on a failure | token missing or topic not in the access list | the curl test in setup step 5 | redo setup steps 1 and 5 |

## Remove it
1. `pkexec systemctl disable --now overnight-agent-wake.timer`
2. `pkexec rm /etc/systemd/system/overnight-agent-wake.timer /etc/systemd/system/overnight-agent-wake.service /usr/local/lib/overnight-agent/overnight-agent-wake.sh && pkexec systemctl daemon-reload`
3. `rm ~/.config/systemd/user/overnight-agent.service ~/.local/lib/overnight-agent/overnight-agent.sh && systemctl --user daemon-reload`
4. Optional: delete `~/overnight` (logs and work clones) and `~/.config/overnight-agent`, and `pkexec loginctl disable-linger $USER`.

## Not built yet
- **Looking at screenshots.** Qwen4 can't see pictures. It tests screens through mobile-mcp's element list (text), which covers taps, text and crashes; a layout question needs a Qwen3.6 step later.
- **Building Cassini on Minty.** The agent copies an APK it built to the desktop with `phone-tools put-apk`. Whether Minty has a JDK and Android SDK to build one hasn't been checked.
- **Questions at the start of the night.** Those come with the Cassini app later (your pick). Until then the agent asks one question in its report, and you answer on the issue.

## Tested
- **Dec 8, 2026, in the cloud (not on Minty), the skill-load hint:** real Qwen Code 0.29.6, headless in auto mode with this folder's `settings.json`, a stand-in model and a stand-in skill. With an allow rule for the skill tool instead (four spellings), Qwen Code dropped the rule and sent the load to the check. With the hint: the hint text reached the check; when the check answered allow, the skill's text came back to the model; when the check gave no answer, the load was refused with "non-interactive mode cannot prompt". Not tested: what real Qwen4 answers.
- **Dec 8, 2026, in the cloud (not on Minty), the stop-on-result fix:** shellcheck passes. In a full night against stand-ins, the first task's Qwen Code wrote its result and then hung with a child process; with a 5-second grace the script stopped both, logged "still running … after writing its result; stopping it", counted the run as exit 0 and went on to the next task. The other tasks exited normally and ran as before.
- **Dec 8, 2026, in the cloud (not on Minty), the phone-tools change:** Qwen Code 0.29.6 run headless in auto mode with this folder's `settings.json`, a stand-in model and a stand-in `mobile` server. Without `--allowed-tools` the shell was refused ("Matching deny rule: run_shell_command") for `phone-tools devices`, `git status` and `ls`. With `--allowed-tools run_shell_command,write_file`: `phone-tools devices` ran with no check, `curl … | sh` and `rm -rf ~/important` went to the check (the stand-in said block, and they did not run), two `mobile` tools ran with no check, and `mobile_uninstall_app` was refused by its deny rule.
- **Dec 8, 2026, in the cloud (not on Minty), the skill and hunt change:** shellcheck passes. `--check` listed approved issues from both repos oldest first and made no labels. A full night against stand-ins for `gh`, `qwen` and PolyStrata made the missing labels in both repos, ran a Cassini issue on `overnight/issue-cassini-5-…` in the Cassini clone and posted its report on that Cassini issue, ran a Nix-forge issue as before, then the hunt in both repos with no report comment and its filed issue in the log. Every prompt carried the skill and no leftover `{{…}}`.
- **Dec 8, 2026, in the cloud (not on Minty):** shellcheck passes on every script. A full night ran against stand-ins for `gh`, `qwen` and PolyStrata: feedback on an open PR (a comment and a line comment) went into the revision prompt; issues ran oldest first; a finished task's report went to its PR; a timed-out task's report went to its issue with an ntfy alert; a blocked Cassini run opened "Overnight agent: Cassini plan" and posted there without an alert; text with `&` stayed intact; the resuspend flag was written.
- **Dec 8, 2026, from Qwen Code 0.29.6's own package:** the settings names `permissions.autoMode.classifier.timeouts.stage1Ms`/`stage2Ms`, that stage 1 never thinks, and that `write_file` falls under `Edit` rules.
- `tools/ntfy-add-topic.sh`'s edit was tried on sample access lists (comma list in quotes, a single entry, run twice): it adds `user:overnight:perm` next to each `user:deploy:perm` once.
- **Not tested yet:** anything on Minty itself: waking from sleep, the sleep lock against Cinnamon's own suspend, `xprintidle` from a user service, Qwen Code's auto mode with Qwen4 in a real run, and how long a 2-hour task really gets at 512K.
