---
name: planning
description: "Use at the start of EVERY task, before you change anything. Write a thorough plan to PLAN.md in the task's folder, then follow it as a checklist and tick each item off. Never commit PLAN.md."
---

# Plan first, then do

You work best with a written plan. The plan is your memory: when you lose the thread, read PLAN.md.

## Before you change anything
1. Read the task twice, then read the files and docs it names.
   Check: you can say in one sentence what "done" looks like.
2. Keep PLAN.md out of git. In the task's folder run:
   `echo PLAN.md >> "$(git rev-parse --git-path info/exclude)"`
   (that adds a line to `.git/info/exclude`). If the folder is not a git repo, skip this.
   Check: `git status --short` does not list PLAN.md after you write it.
3. Write `PLAN.md` in the task's folder. Use these headings:
   - **Goal:** one sentence.
   - **Done when:** the tests or commands that must pass.
   - **Facts I checked:** each with the command you ran. Not guesses.
   - **Steps:** a checklist, one action per line, in order, each with a `Check:`.
   - **Unknowns:** what you could not find out. If only Riley can answer, stop and ask.
   Check: every step starts with `- [ ]` and has a `Check:` line.
4. Reread the plan once. Cut steps that are not needed. Add the ones you forgot.
   Check: the last step runs the tests from "Done when".

## While you work
5. Do the first unticked step. Run its check. Read the output.
6. If the check passes, edit PLAN.md and change that line from `- [ ]` to `- [x]`.
   If it fails, fix it before you move on. Do not tick a step that did not pass.
7. If you learn the plan is wrong, change PLAN.md first, then go on.
8. Repeat from step 5 until every line is `- [x]`.

## At the end
9. Run the "Done when" commands once more.
   Check: they pass, and `git status --short` still does not list PLAN.md.
10. Say what you did, and what is left, in plain words. PLAN.md stays in the folder; it is never part of a pull request.
