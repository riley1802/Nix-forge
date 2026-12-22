# Cassini codebase map: where each kind of change goes

Checked against Cassini `main` at 208e981 (Dec 19 2026, v0.6.0). Paths move; confirm each with `ls` or `grep` before you rely on it.

## Hub (`backend/hub/`, Python, FastAPI, asyncio, Postgres via asyncpg)

| You need | Where | Copy the pattern from |
|---|---|---|
| A setting | `Settings.__init__` in `hub/app.py`: `env.get("JARVIS_<NAME>", "<default>")`, which reads `CASSINI_<NAME>` first (the desktop sets the `CASSINI_` names since Dec 2026; a later Cassini PR renames them in the code). A secret is a `JARVIS_<NAME>_FILE` path, read at use time, never logged | `CASSINI_FLINT_KEY_FILE` |
| A table or column | a new step at the END of `db.MIGRATIONS` in `hub/db.py`, plus store methods in the same file's style. Never edit an old step: the hub runs them in order at start and records them in `schema_steps` | the last steps in `MIGRATIONS` |
| Chat tools | their own module `hub/tools_<feature>.py`; register in `hub/tools.py` with one `register(...)` line each, and one `register_undo("<kind>", fn)` per tool that changes data. The reply shows what changed with an Undo | `tools_work.py`, `tools_health.py` |
| A timer or background loop | a watcher class with `watch()` (the loop) and `tick(now=...)` (one pass, callable from tests with a fixed time). Local time: `db.HEALTH_TZ` (America/Chicago) | `hub/health_checkins.py` (`CheckinWatcher`) |
| Something at the nightly dreaming run | `hub/dreaming.py` (4 AM, `CASSINI_DREAM_HOUR`) | `dreaming.py` itself |
| A model call | `hub.flint.ask(messages, emit, priority=..., model=...)` in `hub/flint.py`. `CHAT = 0` beats `BACKGROUND = 1`. One model loads at a time on Minty | `health_plan.py`, `dreaming.py` |
| The gaming check (before EVERY model call from feature code) | `ok, reason = await dreaming.check_minty_ready(hub)`; if not ok, make no model call and log `reason` | `dreaming.py` |
| Telling the app something | `await hub.broadcast(event)` (all signed-in devices) | `hub/app.py` |
| A new app-to-hub message | `backend/hub/PROTOCOL.md` first, then the handler in `hub/app.py` | how Tasks and `health.checkin` are written in `PROTOCOL.md` |
| Prompts | `backend/hub/prompts/` (system prompt, soul seed). Cassini's own files (`user.md`, `soul.md`, `opinions.md`, `health.md`) live in the database, never in the repo (the repo is public) | `hub/prompts.py` |

Models (PolyStrata on Minty, the names the hub maps in `CASSINI_MODE_MODELS`): Qwen3.6 for text a person reads (Auto/Fast), Qwen4 for code (Smart), Flint. Read the mapping; don't hard-code a model name.

### Hub tests

- `backend/hub/tests/`, pytest. `conftest.py` starts a throwaway Postgres (`initdb`), a fake Flint and a fake router, and the real hub. So tests need Postgres binaries on PATH.
- Command: `nix-shell backend/hub/shell.nix --run 'cd backend/hub && python3 -m pytest -q -p no:cacheprovider'` (same as CI).
- Minty has no `nix`. Cursor ran them on Minty Dec 19 in a Python venv with the packages listed in `backend/hub/shell.nix` (178 passed). If neither works, say so; CI and Nix-forge's `nix flake check` run them again.
- One test file per feature: `tests/test_<feature>.py`.

## App (`app/`, Kotlin + Jetpack Compose)

Package id `dev.riley.cassini`; the code still says `dev.riley.jarvis` (leave it). Source root `app/src/main/kotlin/dev/riley/jarvis/`.

| You need | Where | Copy from |
|---|---|---|
| A screen | `ui/<feature>/<Feature>Screen.kt` + `<Feature>ViewModel.kt` | `ui/tasks/`, `ui/health/` |
| A tab | `ui/shell/BottomBar.kt`: `enum class Tab`, `PILL_TABS` (four pill spots; Health is its own button). Tab spots are Riley's call | - |
| Hub messages | `data/hub/HubProtocol.kt` (types), `data/hub/Hub<Feature>Repository.kt`, `data/hub/HubClient.kt` | `HubHealthRepository.kt`, `HubTaskRepository.kt` |
| Phone notifications | `alerts/` | `HealthCheckinAlerts.kt`, `AlertReceiver.kt` |
| Look | `ui/theme/`, `ui/components/` (`Primitives.kt`, `Sheet.kt`, `SwipeToDelete.kt`, `StatusRing.kt`), `ui/icons/JarvisIcons.kt`, `docs/app-design.md` | - |
| Markdown text | the existing `MarkdownText` in the chat UI | - |

`data/FakeData.kt` is old sample data. Don't add to it, and never show it as real.

### App tests

- JVM: `app/src/test/kotlin/dev/riley/jarvis/` (ViewModels, repositories), with `MainDispatcherRule.kt`. Run `gradle testDebugUnitTest`.
- Compose UI: `app/src/androidTest/`. CI only compiles them; run them on the desktop emulator when the screen matters (skill `android-tooling`).
- Build: `gradle testDebugUnitTest assembleDebug` needs JDK 21, Gradle 9.9.2, the Android SDK.

## Nix-forge side (desktop)

- The hub's code is pinned in `modules/cassini/cassini-hub/cassini-hub.nix` (`cassini = pkgs.fetchFromGitHub { ... rev = ...; hash = ...; }`). A hub change only goes live through a Nix-forge PR that moves that pin. See `ship-and-release.md`.
- Hub env vars for a new feature are set in the same module. Secrets: agenix file in `secrets/`, `LoadCredential`, then a `CASSINI_..._FILE` env var in the Nix module (the hub code reads it as `JARVIS_..._FILE` until a later Cassini PR renames it). Copy how `cassini-hub-polystrata` is wired.
- Hub guide: `docs/guides/cassini-hub.md` (add a bullet for what the new pin adds). New service: its own guide plus a section in `docs/master-user-guide.md`.
- Cassini's data on the desktop lives on `/data` (Riley, Dec 17: "Cassini owns that data drive"): anything that isn't a core hub table (files, caches, indexes, mail, documents) goes there. Core tables stay in the shared Postgres.

## Gotchas that already happened

- `pkexec` drops PATH and cwd: `pkexec env "PATH=$PATH" <cmd>` and full paths. `pkexec` doesn't work over SSH.
- A Nix-forge PR aimed at `main` gets a red X. Base is `staging`.
- The hub read-only database check works without a password from the desktop as rileyt: `psql -d cassini`.
- Service state dirs under systemd hardening are read-only unless the module lists them (the MiniCPM-OCR deploy broke this way, Dec 18).
- A model job whose stream goes quiet is killed after 120 s (`CASSINI_FLINT_STALL_SECONDS`); long background jobs must stream or set their own limit.
- The Compose UI tests compiling is not the same as them passing. Say which.
