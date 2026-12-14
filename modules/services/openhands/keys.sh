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

# True if GitHub lets the token see both repos.
works() {
  local repo code
  for repo in riley1802/Nix-forge riley1802/Cassini; do
    code="$(printf 'header = "Authorization: Bearer %s"\n' "$1" |
      curl -s -m 30 -o /dev/null -w '%{http_code}' -K - "https://api.github.com/repos/$repo")"
    if [ "$code" != 200 ]; then
      echo "GitHub answered $code for $repo: the token was not saved." >&2
      return 1
    fi
  done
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
ask "NIGHT token (openhands-overnight: read and write)."
if [ -n "$token" ]; then
  if works "$token"; then
    printf '%s\n' "$token" >"$state/.write.new"
    chown openhands:openhands "$state/.write.new"
    mv "$state/.write.new" "$write_token"
    echo "Night token saved."
  else
    failed=1
  fi
fi

ask "DAY token (openhands-day-read: read only)."
if [ -n "$token" ]; then
  if works "$token"; then
    {
      grep -v '^GH_TOKEN=' "$day_env"
      printf 'GH_TOKEN=%s\n' "$token"
    } >"$day_env.new"
    mv "$day_env.new" "$day_env"
    echo "Day token saved. Restarting the day copy (a running chat stops)..."
    systemctl restart podman-openhands-day.service
  else
    failed=1
  fi
fi

echo "Setting up the day copy..."
systemctl restart openhands-day-configure.service
[ "$failed" = 0 ] || exit 1
echo "Done: http://127.0.0.1:8100/canvas/"
