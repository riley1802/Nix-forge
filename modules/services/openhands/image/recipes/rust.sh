#!/usr/bin/env bash
# Rust stable through rustup, in /opt/rustup and /opt/cargo (the agent's user may
# write there, so `cargo install` and `rustup component add` work).
# Pinned: the rustup installer (hash below); the toolchain is "stable" at build time.
set -euo pipefail
RUSTUP_VERSION=1.29.3
RUSTUP_SHA256=b1c8cb14e30889e7e2999e6b69e62d9e9b9ffc0f4df8180564d306d9680e6c55

cd "$(mktemp -d)"
curl -fsSL -o rustup-init \
  "https://static.rust-lang.org/rustup/archive/${RUSTUP_VERSION}/x86_64-unknown-linux-gnu/rustup-init"
echo "${RUSTUP_SHA256}  rustup-init" | sha256sum -c -
chmod +x rustup-init
RUSTUP_HOME=/opt/rustup CARGO_HOME=/opt/cargo ./rustup-init -y --no-modify-path \
  --profile minimal --default-toolchain stable
chown -R "${AGENT_UID:?}:${AGENT_UID}" /opt/rustup /opt/cargo
# On the default PATH even when a shell resets it (login shells do).
for tool in cargo rustc rustup rustdoc; do ln -s "/opt/cargo/bin/$tool" "/usr/local/bin/$tool"; done
