---
name: "cassini-and-ledger-rush"
description: "Use when working in Riley's app repos riley1802/Cassini (Kotlin + Compose Android app and the Python hub) or riley1802/ledger-rush (Godot 4 tycoon game for Android): what to read first, how to build and test, what not to touch (versions, signing, secrets), and how releases work."
---

# Cassini and Ledger Rush

Two Android apps, two repos. Both build and test on GitHub; release signing happens only on the desktop's runners, where the keys live. **Never raise a version, sign, or touch keys**: raising the version on `main` publishes a signed release to Riley's phone.

## Cassini (`riley1802/Cassini`)

Riley's assistant app ("Jarvis" in older names means Cassini). Kotlin + Jetpack Compose app in `app/`, package `dev.riley.cassini` (code still says `dev.riley.jarvis`; leave it). The hub (`backend/hub/`, FastAPI, WebSocket, Postgres + pgvector) runs on the desktop as `jarvis-hub`.

Adding or changing a Cassini feature with Riley at the computer: load skill `cassini-feature-add`; it carries the whole flow, including the one version-bump exception he allowed.

Read before you change anything, in order: `QWEN.md`, then `docs/build-plan/rules.md` (Riley's rules: they win), `status.md`, `roadmap.md`, `open-picks.md`. The approved plan is `docs/plan/cassini-plan.md`; where it and `docs/build-plan/` disagree, `docs/build-plan/` is newer.

- Tests with every change: app `gradle testDebugUnitTest` (JVM) and Compose UI tests in `app/src/androidTest` (CI compiles them); hub `nix-shell backend/hub/shell.nix --run 'cd backend/hub && python3 -m pytest -q'`.
- Protocol changes (`backend/hub/PROTOCOL.md`) go with both the hub and the app and their tests, in one PR.
- Never change `versionName`/`versionCode` in `app/build.gradle.kts`.
- A piece that needs a choice not written in the build plan: stop that piece and put one question, with 2 or 3 options and facts, in your report. Never pick for him.
- Keep the picked look (`docs/app-design.md`). No orange anywhere; don't add amber or gold either.
- Device testing: skill `android-tooling`.
- Riley wants Cassini built by the overnight agent ("dont start cassini, i want that to be done on the overnight build agent"). By day, start Cassini work only when he asks.

## Ledger Rush (`riley1802/ledger-rush`)

An original business tycoon game for Android, built in Godot 4.7.2, portrait, made for the Fold7. Design: `PLAN.md` (top rule: it has to make sense; decided items quote Riley). Open design questions: `QUESTIONS.md`, asked one at a time. Modding: `MODDING.md`. Module map: `docs/modules.md` (generated; don't edit by hand).

- Code is in `scripts/<module>/`, one public script per module; files starting with `_` are private to their folder. Data in `data/*.json`, checked against `schemas/`.
- The same checks CI runs:
  ```bash
  gdlint scripts tests && gdformat --check scripts tests
  python3 tools/check_modules.py --check
  godot --headless --path . --import
  godot --headless --path . -s res://tests/run_tests.gd
  ```
  CI also compares every screen at both Fold sizes with `tests/screens/approved/` and tests swipe scrolling. A changed screen needs Riley to approve the new image.
- Never change `version/name` or `version/code` in `export_presets.cfg`: a new version on `main` is released, signed by the desktop.
- "solid, reliable", "I want to be proud of this": no shortcuts, no disabled tests.

## Both repos

- Branch per piece, PR into `main`, a description (Before / After / How / tested and not tested). Never push `main`, never merge, never force-push. Riley says "merge".
- Never add, read or move secrets; keystores are agenix secrets on the desktop.
- Only well-known libraries; name each new one in the PR with why.
- Say plainly what ran and what was only compiled.

The CI runners and signing are desktop services (`github-runner-cassini`, `github-runner-ledger-rush`); see skill `desktop-core`.
