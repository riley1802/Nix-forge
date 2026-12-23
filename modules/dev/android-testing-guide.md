---
name: android-ui-testing
description: Test and debug Riley's Android apps (Ledger Rush and any other) through the real UI on the emulator or his Fold 7 on USB - install, launch, look, tap, type, read logs and crashes, and save working steps as Maestro flows. Use whenever an Android app change needs checking beyond unit tests.
---

# Android UI testing on the NixOS desktop

This machine has one Android SDK at `/etc/android-sdk` (`ANDROID_HOME`), the
`android-emu` command, `adb`, `maestro`, `scrcpy`, Android Studio, and two MCP
servers: `mobile` (mobile-mcp: look, tap, type, swipe, logs, crashes, screen
recording, fold) and `maestro` (inspect the screen, run flows, save tests).

## Devices

- Emulator `cassini-test` (API 36, Google APIs, foldable profile when the SDK
  has one). Start it with `android-emu start`; it runs headless. Riley can
  watch it with `android-emu start --window`, or `scrcpy -s emulator-5554`.
- Riley's Galaxy Z Fold 7 on a USB cable. It is his real phone.
- `adb devices` lists both. When both are there, always pass the serial
  (`adb -s SERIAL`, the device id in mobile-mcp, `maestro --device SERIAL`).

Use the emulator by default. Use the Fold only for what the emulator cannot
show: the cover screen and folding, passkeys and fingerprint, the real mic and
speaker, Samsung One UI, real-network behaviour.

## On the Fold, never without Riley's yes in this conversation

- uninstalling an app, `pm clear`, or clearing app data (it signs him out and
  can delete his data)
- sending messages, posting, paying, or changing account or security settings
  in any app
- touching apps other than the one under test
- changing system settings

Installing a newer build of the app under test (`adb install -r`, which keeps
data) is fine.

## The loop

1. Get the build: `./gradlew assembleDebug` in the app repo (the SDK and
   `GRADLE_OPTS` are already set for NixOS), or the APK from the release.
2. Install: `adb -s SERIAL install -r path/to/app.apk`.
3. Clear old logs, then launch: `adb -s SERIAL logcat -c`, then launch with the
   `mobile` tools or `adb shell monkey -p PACKAGE 1`.
4. Explore with the `mobile` tools. Read the element list first
   (`mobile_list_elements_on_screen`) and tap by element; use a screenshot when
   the layout itself is the question.
5. Watch for failures: `adb -s SERIAL logcat -d -v time *:E` and
   `adb -s SERIAL logcat -d --pid=$(adb -s SERIAL shell pidof PACKAGE)`, plus
   `mobile_list_crashes` / `mobile_get_crash`. A crash's stack trace is the
   bug report: file and line first.
6. When a path works, save it as a Maestro flow in the app repo under
   `.maestro/` (one flow per user journey, named for it, e.g.
   `.maestro/sign-in-with-pin.yaml`) and run `maestro test .maestro/` before
   saying a change works.
7. Report with evidence: the flow results, the log lines, and the screenshot
   path. Never say something works without having run it.

## Jetpack Compose

Compose exposes its UI through semantics. Elements without text or a
`contentDescription` show up without names; if a control can't be found by
name, say so and suggest adding `Modifier.testTag(...)` with
`testTagsAsResourceId = true`, or a content description, instead of tapping by
coordinates in a saved flow.

## Performance

For speed and memory, Riley has Android Studio's profiler (Studio runs on this
same SDK). From the shell: `adb shell dumpsys gfxinfo PACKAGE` (frame times)
and `adb shell dumpsys meminfo PACKAGE`.
