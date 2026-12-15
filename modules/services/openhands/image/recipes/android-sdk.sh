#!/usr/bin/env bash
# The Android SDK in /opt/android-sdk (ANDROID_HOME), enough to build Cassini:
# compileSdk 37 (app/build.gradle.kts), build tools 36.0.0 (the desktop's own SDK
# uses the same), platform tools. Gradle fetches anything else it asks for; the
# agent's user may write here. Needs the JDK (installed before this runs).
# Pinned: the command line tools 21.0 (hash below; Google lists the same as its
# sha1). It is the last release with the classic sdkmanager: from 22.0 on,
# sdkmanager downloads an unpinned "Android CLI" that collects usage data.
# sdkmanager checks each package it downloads against Google's checksums.
# Running it accepts Google's Android SDK licence for Riley, as his desktop's own
# SDK does (modules/dev/android-testing.nix).
set -euo pipefail
CMDLINE_BUILD=15641748
CMDLINE_SHA256=a66d5ef0238fc0162e9c1446602ce0dd41702d4dd7a94d2ce42d12b7f80baf7e
export ANDROID_HOME=/opt/android-sdk

cd "$(mktemp -d)"
curl -fsSL -o cmdline.zip "https://dl.google.com/android/repository/commandlinetools-linux-${CMDLINE_BUILD}_latest.zip"
echo "${CMDLINE_SHA256}  cmdline.zip" | sha256sum -c -
mkdir -p "$ANDROID_HOME/cmdline-tools"
unzip -q cmdline.zip -d "$ANDROID_HOME/cmdline-tools"
mv "$ANDROID_HOME/cmdline-tools/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
SDKMANAGER="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
# `yes |` would fail the pipeline when sdkmanager stops reading; feed it differently.
"$SDKMANAGER" --licenses < <(yes) >/dev/null
"$SDKMANAGER" "platform-tools" "platforms;android-37.0" "build-tools;36.0.0"
chown -R "${AGENT_UID:?}:${AGENT_UID}" "$ANDROID_HOME"
ln -s "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" /usr/local/bin/sdkmanager
