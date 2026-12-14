# shellcheck shell=bash
# Run: pkexec openhands-keys
# Copies PolyStrata's key from Minty, takes the two GitHub tokens, and saves
# the day copy's settings. Nothing typed or copied is shown.
set -euo pipefail
: "${OPENHANDS_STATE:=/var/lib/openhands}"
: "${OWNER_USER:=rileyt}"
if [ "$(id -u)" != 0 ]; then
  echo "Run it as: pkexec openhands-keys" >&2
  exit 1
fi
umask 077
state="$OPENHANDS_STATE"
model_key="$state/polystrata.key"
write_token="$state/github-write.token"
day_env="$state/day/env"
tmp="$(mktemp "$state/.keys.XXXXXX")"
trap 'rm -f "$tmp"' EXIT

# runuser may reset PATH, so ssh goes by its full name.
if runuser -u "$OWNER_USER" -- "$(command -v ssh)" -o BatchMode=yes -o ConnectTimeout=8 laptop cat .config/polystrata/api-key >"$tmp" && [ -s "$tmp" ]; then
  chown openhands:openhands "$tmp"
  mv "$tmp" "$model_key"
  echo "PolyStrata key saved."
elif [ -s "$model_key" ]; then
  echo "Minty did not answer; keeping the PolyStrata key already here."
else
  echo "Could not copy the key from Minty. Is Minty awake? Nothing changed." >&2
  exit 1
fi

# Does the token have exactly the permissions it needs, on both repos? (See
# overnight/token.sh, which Nix puts in front of this.) Says what is wrong.
suits() { # night|day, token
  local repo problems
  problems="$(for repo in riley1802/Nix-forge riley1802/Cassini; do
    GH_TOKEN="$2" token_problems "$repo" "$1"
  done)"
  [ -z "$problems" ] && return 0
  printf '%s\n' "$problems" >&2
  echo "Fix the token on github.com (Edit, then Add permissions) and run this again." >&2
  return 1
}

# Waits for a paste. Sets "token"; empty means keep what is there.
ask() {
  token=""
  echo
  echo "$1"
  echo "Paste it and press Enter (nothing will show). Only Enter keeps the current one."
  IFS= read -rs token || true
  token="${token//[[:space:]]/}"
}

failed=0
# Enter keeps the saved token, so that one has to pass the same test.
saved="$(cat "$write_token" 2>/dev/null || true)"
ask "NIGHT token (openhands-overnight: read and write)."
if [ -z "${token:-$saved}" ]; then
  echo "No night token saved yet."
elif ! suits night "${token:-$saved}"; then
  echo "Night token not accepted; nothing about it was changed." >&2
  failed=1
elif [ -n "$token" ]; then
  printf '%s\n' "$token" >"$state/.write.new"
  chown openhands:openhands "$state/.write.new"
  mv "$state/.write.new" "$write_token"
  echo "Night token saved."
else
  echo "Night token already saved: it passes."
fi

saved="$(sed -n 's/^GH_TOKEN=//p' "$day_env" 2>/dev/null | head -n 1)"
ask "DAY token (openhands-day-read: read only)."
if [ -z "${token:-$saved}" ]; then
  echo "No day token saved yet."
elif ! suits day "${token:-$saved}"; then
  echo "Day token not accepted; nothing about it was changed." >&2
  failed=1
elif [ -n "$token" ]; then
  {
    grep -v '^GH_TOKEN=' "$day_env"
    printf 'GH_TOKEN=%s\n' "$token"
  } >"$day_env.new"
  mv "$day_env.new" "$day_env"
  echo "Day token saved. Restarting the day copy (a running chat stops)..."
  systemctl restart podman-openhands-day.service
else
  echo "Day token already saved: it passes."
fi

echo "Setting up the day copy..."
systemctl restart openhands-day-configure.service
[ "$failed" = 0 ] || exit 1
echo "Done: http://127.0.0.1:8100/canvas/"
