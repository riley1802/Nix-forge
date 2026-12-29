#!/usr/bin/env bash
# Installs (or updates) the watcher on Minty that runs the desktop's Rust
# server while Rust is open here. No password needed; Steam and Rust's launch
# option stay as they are. Run it as yourself, from a Nix-forge clone, after
# the desktop has deployed the matching change:
#   bash minty/rust-server-watch/install.sh
# Safe to run again. Take it off: docs/guides/rust-server.md, "Remove".
set -euo pipefail

src="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
lib="$HOME/.local/lib/rust-server-watch"
unitdir="$HOME/.config/systemd/user"
unit=rust-server-watch.service
desktop=rileyt@nixos.taile9f484.ts.net

[[ -x /usr/bin/python3 ]] || { echo "RESULT: /usr/bin/python3 missing"; exit 1; }

echo "== offline tests"
/usr/bin/python3 -B "$src/test_rust_server_watch.py" 2>&1 | tail -3

echo "== the desktop"
if ssh -n -o BatchMode=yes -o ConnectTimeout=10 "$desktop" command -v rust-server-minty-open >/dev/null; then
  echo "OK   it answers, and has rust-server-minty-open"
else
  echo "RESULT: not installed. The desktop is off, or hasn't deployed this change yet."
  exit 1
fi

echo "== install"
mkdir -p "$lib" "$unitdir"
install -m 0644 "$src/rust_server_watch.py" "$lib/rust_server_watch.py"
install -m 0644 "$src/systemd/$unit" "$unitdir/$unit"
systemctl --user daemon-reload
systemctl --user enable "$unit" 2>/dev/null
systemctl --user restart "$unit"
sleep 2
if systemctl --user -q is-active "$unit"; then
  echo "RESULT: OK. Open Rust, and the desktop's server starts."
else
  echo "RESULT: installed, but it isn't running. Check: journalctl --user -u rust-server-watch -n 20"
  exit 1
fi
