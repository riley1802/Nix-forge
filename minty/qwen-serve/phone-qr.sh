#!/usr/bin/env bash
# Show the QR codes that get the Fold into Qwen Code. Run it on Minty, any time:
#   bash ~/Nix-forge/minty/qwen-serve/phone-qr.sh
# The token never changes on its own, so these codes stay good until you make a
# new token. Both codes are secrets: anyone who scans one can run commands as you.
set -euo pipefail

conf="${XDG_CONFIG_HOME:-$HOME/.config}/qwen-serve"
link_file="$conf/phone-link"
token_file="$conf/token"

if ! command -v qrencode >/dev/null; then
  echo "MISS qrencode isn't installed. Install it once with: pkexec apt install qrencode"
  exit 1
fi
if [[ ! -s "$link_file" || ! -s "$token_file" ]]; then
  echo "MISS no phone link yet. Run the installer first: bash ~/Nix-forge/minty/qwen-serve/install.sh"
  exit 1
fi

echo "1) Phone link: scan with the Fold's camera and open it in Chrome. You're signed in."
qrencode -t ANSIUTF8 -m 2 <"$link_file"
echo
echo "2) Token only: for the page's token box (after you close the tab, it asks for it)."
echo "   Scan, copy the text, paste it in the box. If Chrome offers to save it as a"
echo "   password, say yes and it fills in by itself next time."
qrencode -t ANSIUTF8 -m 2 <"$token_file"
