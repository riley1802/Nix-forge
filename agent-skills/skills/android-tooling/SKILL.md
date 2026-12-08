---
name: "android-tooling"
description: "Use when an Android app (Cassini, Ledger Rush) needs to be installed, run, tapped through, screenshotted or debugged on the emulator or Riley's Fold, from Minty or the desktop: android-emu, adb, Maestro flows, mobile-mcp tools (mobile_*), the phone gate key ~/.ssh/overnight-phone, no devices found, or which device to use."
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

## From Minty: the phone gate

Minty reaches the desktop with the forced-command key `~/.ssh/overnight-phone`. That key runs **only** the desktop's phone gate, never a shell:

```bash
ssh -i ~/.ssh/overnight-phone rileyt@nixos devices
```

Gate commands: `devices`, `emu start`, `emu stop`, `emu status`, `put-apk NAME` (copies an APK across for install), `mobile` and `maestro` (the two tool servers). In Qwen Code the last two show up as the MCP tools `mobile_*` and `maestro`; use the tools, not raw ssh, for looking and tapping.

If the key is refused or a command is unknown, the gate is not set up (or not deployed yet). Report it. Don't try other keys or `ssh rileyt@nixos` with a shell to get around it.

## On the desktop: direct

| Step | Command |
| --- | --- |
| Start emulator (gives up after 5 min) | `android-emu start` (`--window` to show it) |
| Is it up? | `android-emu status` → `emulator-5554 booted=1`; `adb devices` |
| Stop / fresh one | `android-emu stop`; `android-emu reset` then `start` |
| Watch the screen | `scrcpy -s emulator-5554` |
| Stuck adb | `adb kill-server && adb start-server` |

The full desktop loop is the skill `android-ui-testing` (`/etc/android-testing/GUIDE.md`).

## The test loop (fast and reliable)

1. Build: `./gradlew assembleDebug` (Cassini) or the CI APK (Ledger Rush is Godot; skill `cassini-and-ledger-rush`).
2. Install: `adb -s SERIAL install -r app.apk`.
3. `adb -s SERIAL logcat -c`, then launch (`mobile` tools, or `adb shell monkey -p PACKAGE 1`).
4. Look with `mobile_list_elements_on_screen` first and tap by element. Take a screenshot only when the layout itself is the question; pictures are slow on the local model.
5. Errors: `adb -s SERIAL logcat -d -v time '*:E'`, `mobile_list_crashes`. The crash's stack trace (file and line) is the bug report.
6. A path that works becomes a Maestro flow in the app repo, `.maestro/<journey>.yaml`, and `maestro test .maestro/` passes before you say it works.
7. Report what ran, what passed and what was only compiled. Never claim it works without a run.

Packages: Cassini `dev.riley.cassini`. Compose elements without text or `contentDescription` have no name: suggest a `testTag`, don't save coordinate taps in a flow.

## Gotchas

- "No access to /dev/kvm" or no boot: `tail -n 40 ~/.local/state/android-emu.log` on the desktop.
- The emulator uses the CPU, not the GPUs; it is slow to boot (minutes). Start it once and reuse it.
- Don't start an emulator on Minty; the one emulator is on the desktop.

Full guide: `~/Nix-forge/docs/guides/android-testing.md`.
