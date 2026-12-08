---
name: "android-tooling"
description: "Use when an Android app (Cassini, Ledger Rush) needs to be installed, run, tapped through, screenshotted or debugged on the emulator or Riley's Fold, from Minty or the desktop: android-emu, adb, Maestro flows, mobile-mcp tools (mobile_*), phone-tools or the phone gate key ~/.ssh/overnight-phone, logcat, no devices found, or which device to use."
---

# Android tooling: emulator and Fold

All phone tooling lives on the **desktop** (`nixos`): one Android SDK (`/etc/android-sdk`), the emulator `cassini-test`, `adb`, Maestro, mobile-mcp and scrcpy. Minty has none of it and never runs an emulator: it reaches the desktop's tools.

## Which device

- **The emulator by default.** `cassini-test`, API 36, a foldable profile, headless, shows in adb as `emulator-5554`.
- **The Fold** (Riley's real phone, on the desktop's USB cable) only for what the emulator can't show: the cover screen and folding, passkeys and fingerprint, real mic and speaker, Samsung One UI, real networks.
  - Use it only when it already shows in the device list. Never ask Riley to plug it in.
  - By day, ask Riley before using it. At night the overnight agent may use it when it is listed (his Dec 8 pick).
  - On the Fold never uninstall, `pm clear`, clear app data, touch other apps, change settings, or send, post or pay. `adb install -r` of the app under test is fine (it keeps data).
- With both connected, always name the device (`adb -s SERIAL`, `maestro --device SERIAL`, the device id in `mobile_*` tools).

## From Minty: `phone-tools`

Minty reaches the desktop through `phone-tools` (in `~/.local/bin`). It signs in with the phone-tools key `~/.ssh/overnight-phone`, offers only that key, and the desktop runs **only** its phone gate for it, never a shell. Always use `phone-tools`, never a hand-written `ssh` (without `-o IdentitiesOnly=yes` ssh can offer Minty's full key and get a shell login).

| Step | Command on Minty |
| --- | --- |
| What is connected | `phone-tools devices` |
| Emulator | `phone-tools emu start`, `phone-tools emu status`, `phone-tools emu stop` |
| Fresh emulator | `phone-tools emu stop`, then `phone-tools emu reset` (refused while it runs); the next `start` makes a new one |
| Send an APK | `phone-tools put-apk app/build/outputs/apk/debug/app-debug.apk` prints its path **on the desktop**; install that path with `mobile_install_app` |
| Logs | `phone-tools logcat SERIAL` (last 3,000 lines), `phone-tools logcat SERIAL crash` (crash log) |

Looking and tapping go through the MCP tools `mobile_*` (mobile-mcp) and `maestro`, which also run on the desktop through the gate.

**Maestro flows from Minty:** the desktop can't see Minty's files, so a path like `.maestro/sign-in.yaml` means nothing there. Pass the flow's YAML text to the Maestro tool that runs inline YAML. Keep the flow file in the app repo on Minty as the saved copy.

**Stop the emulator when you're done** (`phone-tools emu stop`), even after a failure. The night script stops it too, but don't leave it to that.

If the key is refused or a command is unknown, the gate is not set up or not deployed yet. Report it. Don't try other keys or `ssh rileyt@nixos` with a shell to get around it.

## On the desktop: direct

| Step | Command |
| --- | --- |
| Start emulator (gives up after 5 min) | `android-emu start` (`--window` to show it) |
| Is it up? | `android-emu status` → `emulator-5554 booted=1`; `adb devices` |
| Stop / fresh one | `android-emu stop`; `android-emu reset` (only when stopped) then `start` |
| Watch the screen | `scrcpy -s emulator-5554` |
| Stuck adb | `adb kill-server && adb start-server` |

The full desktop loop is the skill `android-ui-testing` (`/etc/android-testing/GUIDE.md`).

## The test loop (fast and reliable)

1. Build: `./gradlew assembleDebug` (Cassini) or the CI APK (Ledger Rush is Godot; skill `cassini-and-ledger-rush`).
2. Install: `adb -s SERIAL install -r app.apk` on the desktop; from Minty `phone-tools put-apk`, then `mobile_install_app` with the path it printed.
3. `adb -s SERIAL logcat -c`, then launch (`mobile` tools, or `adb shell monkey -p PACKAGE 1`).
4. Look with `mobile_list_elements_on_screen` first and tap by element. Take a screenshot only when the layout itself is the question; pictures are slow on the local model.
5. Errors: `adb -s SERIAL logcat -d -v time '*:E'` on the desktop, `phone-tools logcat SERIAL crash` from Minty, `mobile_list_crashes`. The crash's stack trace (file and line) is the bug report.
6. A path that works becomes a Maestro flow in the app repo, `.maestro/<journey>.yaml`. It passes before you say it works: `maestro test .maestro/` on the desktop, or each flow's YAML through the Maestro tool from Minty.
7. Real-data check: the app must show data from its real source, not built-in stand-ins.
   - Code: `grep -rniE 'mock|fake|dummy|placeholder|lorem|sample data|hardcoded' app/src/main` for stand-in data added or left behind.
   - Screen: read the values with `mobile_list_elements_on_screen` and check each against what its source returns (the hub's API, once it exists).
   - A value with no real source yet: say so in the result. Never count it as passed.
8. Stop the emulator. Report what ran, what passed and what was only compiled. Never claim it works without a run.

Packages: Cassini `dev.riley.cassini`. Compose elements without text or `contentDescription` have no name: suggest a `testTag`, don't save coordinate taps in a flow.

## Gotchas

- "No access to /dev/kvm" or no boot: `tail -n 40 ~/.local/state/android-emu.log` on the desktop.
- The emulator uses the CPU, not the GPUs; it is slow to boot (minutes). Start it once and reuse it.
- Don't start an emulator on Minty; the one emulator is on the desktop.

Full guide: `~/Nix-forge/docs/guides/android-testing.md`.
