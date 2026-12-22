---
name: "cassini-feature-add"
description: "Use whenever Riley asks to add, build or change a feature in Cassini (his Android app plus the hub on the NixOS desktop), even if he only names the idea (\"add X to Cassini\", \"I want Cassini to...\", \"new tab for...\", \"Cassini should be able to...\"). Takes the feature from idea to the Fold: one-topic-at-a-time questions, a job file, hub/app/Nix-forge PRs with tests, merging on his \"merge\", the hub pin PR, the deploy check, the release with the version he types, and the install on the Fold. Riley is at the computer while it runs. Not for Gemini or agy: they may not write Cassini code."
---

# Adding a feature to Cassini

You take one Cassini feature from Riley's idea all the way onto his phone. Riley is at the computer the whole time, so you can ask him things in this conversation. He makes every decision; you do all the work.

This skill was written from the real Cassini build (Dec 2026: chat memory, tools, Cassini's files, dreaming, Health tab, Moonshine voice, Cards). Every rule in it is one he gave or a mistake that already happened once.

## Before anything: who you are

- **Gemini or agy (Antigravity), or any tool running a Gemini model:** stop here. Riley, Dec 18 2026: "Gemini is no longer allowed to work on like important infrastructure like Cassini." Tell him in one line and do nothing else.
- **Any other agent (Qwen Code, opencode, Cursor, Claude Code):** carry on.

## The phases

Work through these in order. Say where you are at the top of each message ("Phase 4 of 9: building the hub part"), because Riley tracks progress that way.

1. Get your bearings
2. Ask Riley the open choices, one topic at a time
3. Write the job file and get his "looks right"
4. Build: hub, app, Nix-forge
5. Verify for real
6. Open the PRs and get them green
7. Merge on his "merge", then the hub pin PR and the deploy check
8. Release with the version number he types
9. Install on the Fold, update the docs, report

Phases 1 to 6 are yours. Phases 7 to 9 each wait on Riley's word at the steps marked **(his word)**.

---

## 1. Get your bearings

1. Find the checkouts. Cassini: `ls -d ~/Cassini ~/cassini ~/duet-work/Cassini 2>/dev/null`; if none, `gh repo clone riley1802/Cassini ~/Cassini`. Nix-forge on Minty: `~/Nix-forge`.
2. `git fetch origin` in both. Start from fresh `origin/main` (Cassini) and `origin/staging` (Nix-forge).
3. Read, in this order: Cassini `QWEN.md`, then `docs/build-plan/rules.md` (his rules, they win over this skill where they differ, except where this skill quotes a newer rule of his), `status.md`, `decisions.md`, `open-picks.md`, `jobs/README.md`. Skim `docs/app-design.md` if the feature has any screen.
4. Check the feature isn't already built or half built: `grep -rni '<keyword>' backend/hub app/src docs` and `gh pr list -R riley1802/Cassini --state all --search '<keyword>'`. Half-built work gets mentioned to Riley, never silently redone.
5. Read `references/codebase-map.md` (this skill's folder). It tells you where each kind of code goes and which existing file to copy the pattern from.

Why: every Cassini feature so far reused a pattern that was already there (tools, watchers, migrations, screens). Finding it first is what keeps the code "separate and modular, but well integrated" instead of a second way of doing the same thing.

## 2. Ask the open choices, one topic at a time

Riley: "Don't let it decide things for me." "one topic, let me decide on that one topic", then the next. "I can't decide without all the information directly in front of me."

1. Make your list of open choices from his idea. The ones that came up in every past feature:
   - Where it shows in the app (a new tab, inside an existing screen, a button, Settings). Tabs are scarce: Health replaced Sessions, Cards replaced Make.
   - How he uses it there (tap, swipe right or left, buttons, an archive to scroll back through).
   - What data it uses, and where that data lives (the hub's Postgres, a desktop service, the phone).
   - Which model, if any. His rule: Qwen4 for code, Qwen3.6 (the prose model) for anything a human reads. One model loads at a time on Minty.
   - When it runs (on request, on a timer, at the 4 AM dreaming run) and whether it may notify him.
   - Whether chat gets tools for it, and what Undo looks like.
   - What it must never do, and what's left out of this job.
   Drop any item his message or `decisions.md` already answers. Don't ask what the files can tell you.
2. Ask ONE topic per message, in this exact shape (his format, Dec 16):

   ```
   **<Feature>: topic 2 of 5, <topic>**

   **Facts:**
   - **<name>:** a few words, real numbers, source
   - **<name>:** ...

   **<The question>?**
   1. **<Option>:** what he gets, what it costs
   2. **<Option>:** ...
   3. **<Option>:** ...

   I suggest 1, since <the one reason that should sway him>.
   ```

   No paragraphs. Real numbers with a source for anything he would compare (size, speed, VRAM, cost, licence). If you don't know a number, say so; never guess one.
3. Wait for his answer. Then the next topic. If he answers with something not on the list, treat his words as his intention, and ask before you read more into them than they literally say.
4. If a choice needs research (a library, a model, a feed), check the official source first and show what you found. Only well-known, reputable options ("the least likely to get me hacked thing").
5. Write every answer down as you get it (phase 3's job file, "Decided" section), with his words and the date and time.

You're done with this phase when no choice is left that would change what you build. Anything that can wait goes into the job file's "Open questions" instead of holding up the build.

## 3. The job file

1. Pick the next number: `ls docs/build-plan/jobs/`. Write `docs/build-plan/jobs/NN-<short-name>.md` from `references/job-file-template.md`.
2. Show Riley a scan-format summary of it (Goal, the decided list, the parts you'll build, what's left out) and ask "Looks right?". Build only after his yes.

Why: the job file is how the next agent, and Riley in a month, knows what was decided and why. Every finished Cassini feature has one.

## 4. Build

Branches and PRs (his Dec 16 pick "Paired PRs"):

| Part | Repo | Branch | Base |
|---|---|---|---|
| A. Hub + protocol + job file | Cassini | `<feature>-hub` | `main` |
| B. App | Cassini | `<feature>-app`, made from `<feature>-hub` | `main` (description says it sits on part A) |
| C. Desktop service, secret wiring, guides | Nix-forge | `<feature>-<what>` | `staging` |

Skip a part the feature doesn't need. A hub-only change still gets one Cassini PR; an app-only change likewise.

Rules while building (each one has bitten before):

- **The gaming rule.** Riley, Dec 19: "make sure the agent doesn't call ... the AI model just because I'm playing a video game." Any new hub code that calls a model on Minty calls `dreaming.check_minty_ready(hub)` first and makes no model call when it says no. Reuse that function; never write a second gaming check. Test it with a fake hub where `is_gaming` is true and assert zero model calls.
- **Chat comes first.** Background model work uses `flint.ask(..., priority=BACKGROUND)` and never unloads a model someone else is using.
- **Never fake data.** No placeholder rows, sample cards, lorem ipsum or made-up values in `app/src/main`. If a source is missing, show an honest empty state and log why.
- **Protocol changes** (`backend/hub/PROTOCOL.md`) go with both the hub and the app and their tests. Since part B sits on part A, put the protocol text and the hub side in A and say in A's description which app PR uses it.
- **Migrations:** a new step at the end of `db.MIGRATIONS`. Never edit an old step.
- **Look:** match `ui/theme`, `ui/components`, `ui/icons`. No orange anywhere ("I kind of despise the color orange"), and no new amber or gold either. Every control gets a TalkBack label.
- **Secrets:** never make, read, print or commit one. In Nix-forge, wire the agenix secret the way the hub's PolyStrata key is wired (secret -> `LoadCredential` -> `*_FILE` env var), and write Riley's exact steps to add it into the service's guide. The feature must say plainly in the app when its secret is missing ("FreshRSS isn't set up on the hub"), never fail silently.
- **Root:** `pkexec`, never `sudo`, in commands, scripts and docs.
- **Outside APIs:** read the current official docs before you code a call; never write an endpoint from memory.
- **Libraries:** prefer none. Any new one is well known and named in the PR with why.
- **Versions:** never touch `versionName`/`versionCode` in phases 4 to 7. Phase 8 is the only place, and only with the number Riley types. That is his Dec 19 pick for this skill and the one exception to `rules.md`'s "Never change versionName".
- **Nix-forge service checklist:** if part C adds a service, follow skill `nix-forge-changes` ("Adding a service: the whole checklist"): `127.0.0.1` only, Tailscale Serve route, Homepage card, a section in `docs/master-user-guide.md` plus a full `docs/guides/<service>.md`, all in the same PR. Even when part C adds no service, a hub feature that he'll use gets a short section in `docs/guides/cassini-hub.md` describing what the new pin adds.
- **Gotchas:** see `references/codebase-map.md`, "Gotchas".

If you hit a choice that phase 2 missed, stop that piece, finish everything that doesn't depend on it, and ask Riley in the phase 2 format. Never pick a default yourself.

If the same step fails the same way twice, change approach. After two failed fixes, stop and ask Riley one diagnostic question.

## 5. Verify for real

Riley wants claims backed by real output, never "it should work".

1. Hub: `nix-shell backend/hub/shell.nix --run 'cd backend/hub && python3 -m pytest -q -p no:cacheprovider'`. On Minty there is no `nix`; use the hub's venv if one exists (`ls backend/hub/.venv`), otherwise say the hub tests will first run in CI.
2. App: `gradle testDebugUnitTest assembleDebug` (JDK 21, Gradle 9.9.2), plus `gradle compileDebugAndroidTestKotlin` for the Compose UI tests.
3. A screen change: run it on the desktop emulator through `phone-tools` (skill `android-tooling`). Stop the emulator afterwards.
4. Search what you added for stand-in data: `git diff origin/main -- app/src/main | grep -niE 'mock|fake|dummy|placeholder|lorem|sample'`.
5. Keep the real numbers (tests passed/failed, what ran, what was only compiled) for the PR and the report.

Never skip, disable or loosen a test to get green.

## 6. PRs and checks

1. Before opening, list other open PRs in the repo (`gh pr list`) and note any that touch the same files.
2. Push your branch only. Open each PR with this description (Riley: "Always give me a description for GitHub stuff"):

   ```
   Before: <what he sees today, one paragraph>

   After: <what he'll see once merged, one paragraph>

   How: <one short paragraph; name any new library and why>

   Tested: <commands and real results>
   Not tested: <what, and why>

   Sits on: #<n> (only for part B)   Pairs with: Nix-forge #<n> (if any)
   Job file: docs/build-plan/jobs/NN-<name>.md
   ```

3. Wait for the checks (`gh pr checks <n> --watch`). Red: read the log, fix the cause, push all fixes at once.
4. Tell Riley in one scan block: each PR number, one line on what it does, checks green or not, and anything he must do by hand (a secret, one step at a time). Then: "Say merge when you want them in."

## 7. Merge, pin, deploy (his word)

Riley says "merge". Then follow `references/ship-and-release.md`, sections 1 to 3: merge in order, the hub pin PR (that one needs his "merge" too), the deploy check, then one live run of the new feature on the desktop.

If the feature needs a secret, walk Riley through adding it before the live run: one step per message, command first, he pastes the value himself. You never see it.

His "merge" covers the PRs he has seen. A PR that changed after he saw it waits for him.

## 8. Release (his word)

Only if part B changed the app. Ask him exactly: "The app changed. What version should this release be? (now <current versionName>, code <current versionCode>)". Use the number he types; the code goes up by one. Then `references/ship-and-release.md` section 4.

## 9. Fold, docs, report

1. Install: `references/ship-and-release.md` section 5. Only if the Fold already shows in `phone-tools devices`; never ask him to plug it in. Ask "Install v<version> on the Fold now?" first.
2. In Cassini, one small docs PR (`docs/<feature>-done`): `status.md` (what is now live, the date), `decisions.md` (his picks), the job file's open questions as they now stand. This one also waits for "merge".
3. Report, in scan format:
   ```
   **<Feature>: done** (or: stopped at <phase>)

   **Live:**
   - **Hub:** pin <short sha>, deploy green, health ok
   - **App:** v<version> on the Fold (or: not installed, why)

   **Tested:** <real results>
   **Not tested:** <what, why>

   **Still open:**
   1. <question or manual step>
   ```
   End with one concrete next action.

## Talking to Riley (short version of skill `working-with-riley`)

- Lead with the answer or the action. No preamble, no flattery, no "let me know if". Honest grade always.
- Scan format for every status and every choice: bold title line, bold labels ending in a colon, one short line per item, numbered options. No paragraphs.
- "Could you X?" is a question: answer it and wait for his yes.
- Anything he types by hand: one step at a time, command first. For a secret: the command first (so it waits for input), then he copies the secret, then he pastes it.
- Never ask him for a password or a key in chat.
- Errors: cause and fix, matter-of-factly.
