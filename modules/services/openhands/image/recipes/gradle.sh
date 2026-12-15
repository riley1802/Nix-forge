#!/usr/bin/env bash
# Gradle, from Gradle's own download, in /opt/gradle. The version is the one
# Cassini's CI builds with (.github/workflows/build.yml).
set -euo pipefail
GRADLE_VERSION=9.9.2
GRADLE_SHA256=971fcd7150ca4ba04852c0b2ca0d2d0ab9468e14b03473eab19528809914c76b

cd "$(mktemp -d)"
curl -fsSL -o gradle.zip "https://services.gradle.org/distributions/gradle-${GRADLE_VERSION}-bin.zip"
echo "${GRADLE_SHA256}  gradle.zip" | sha256sum -c -
unzip -q gradle.zip -d /opt
ln -s "/opt/gradle-${GRADLE_VERSION}" /opt/gradle
ln -s /opt/gradle/bin/gradle /usr/local/bin/gradle
