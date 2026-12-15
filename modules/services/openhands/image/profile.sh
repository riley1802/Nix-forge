# shellcheck shell=sh
# The same variables the image sets with ENV, for shells that start over from
# /etc/profile (a login shell resets PATH). Installed by the Containerfile.
export RUSTUP_HOME=/opt/rustup CARGO_HOME=/opt/cargo
export ANDROID_HOME=/opt/android-sdk ANDROID_SDK_ROOT=/opt/android-sdk
export PATH="/opt/cargo/bin:/opt/gradle/bin:/opt/android-sdk/platform-tools:$PATH"
