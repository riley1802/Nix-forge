# Job file template

Save as `docs/build-plan/jobs/NN-<short-name>.md` in Cassini, and add its row to the table in `docs/build-plan/jobs/README.md`. Plain words; quote Riley exactly where he decided something. Every finished Cassini job (01 to 08) uses these parts in this order; `08-health-tab.md` is the fullest example.

```markdown
# Job NN: <feature name>

Needs <earlier jobs or "nothing beyond main">. <One line on where to branch from.>

## Goal

<Two or three sentences: what Riley gets, in his terms.>

## Decided (Riley, <date>)

- <Topic> (<time>, pick <n>, "<his exact words if any>"): <what it means in plain words>.
- ...

## Where the code is

- Hub: <files to change or add, and the existing file whose pattern to copy>.
- App: <screens, repositories, tabs>.
- Nix-forge: <module, secret, guide> (or "nothing").

## Steps

1. **<Step>.** <What and why.> Check: <the command or test that proves it>.
2. ...

## Tests

- Hub: <tests/test_<feature>.py, what each covers, including the gaming rule if it calls a model>.
- App: <JVM tests, Compose UI tests>.

## Not in this job

- <What was left out on purpose, with his words if he said so.>

## Open questions (ask Riley, don't pick)

1. <Question, with the options and facts.>
```

Rules for the file:

- No secrets, account names, addresses or health details. The repo is public. Cassini's personal files and health data live only in the hub database.
- A step's "Check" is something that actually runs (a test, a command, a screen on the emulator), not "looks right".
- If a decision changes an older job or `decisions.md`, say so in that file too, in the same PR.
