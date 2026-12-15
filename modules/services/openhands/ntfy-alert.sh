#!/usr/bin/env bash
# Posts one alert to ntfy.   ntfy-alert.sh <title> <message>
#   NTFY_URL, NTFY_TOPIC, NTFY_TOKEN_FILE (a line "apps_token = ...")
# The token goes in on stdin, never on the command line.
set -uo pipefail
title="${1:?title}" message="${2:?message}"
: "${NTFY_URL:?}" "${NTFY_TOPIC:?}" "${NTFY_TOKEN_FILE:?}"
token="$(sed -nE 's/^apps_token[[:space:]]*[=:][[:space:]]*//p' "$NTFY_TOKEN_FILE" 2>/dev/null | head -n 1 | tr -d '\r\n')"
if [[ -z "$token" ]]; then
  echo "ntfy-alert: no apps_token in $NTFY_TOKEN_FILE" >&2
  exit 1
fi
printf 'header = "Authorization: Bearer %s"\n' "$token" |
  curl -fsS -m 30 --retry 3 -K - -H "Title: $title" -H "Priority: high" -H "Tags: warning" -d "$message" "$NTFY_URL/$NTFY_TOPIC" >/dev/null
