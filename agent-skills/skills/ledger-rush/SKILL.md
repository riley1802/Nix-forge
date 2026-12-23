---
name: "ledger-rush"
description: "Use when working in Riley's game repo riley1802/ledger-rush (Godot 4 tycoon game for Android): what to read first, how to build and test, what not to touch (versions, signing, secrets), and how releases work."
---

# Ledger Rush

It builds and tests on GitHub; release signing happens only on the desktop's runner, where the key lives. **Never raise a version, sign, or touch keys**: raising the version on `main` publishes a signed release to Riley's phone.

## The repo (`riley1802/ledger-rush`)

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

## Rules

- Branch per piece, PR into `main`, a description (Before / After / How / tested and not tested). Never push `main`, never merge, never force-push. Riley says "merge".
- Never add, read or move secrets; keystores are agenix secrets on the desktop.
- Only well-known libraries; name each new one in the PR with why.
- Say plainly what ran and what was only compiled.

The release runner is a desktop service (`github-runner-ledger-rush`); see skill `desktop-core`.
