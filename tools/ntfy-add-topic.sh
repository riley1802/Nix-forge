#!/usr/bin/env bash
# Adds a new ntfy topic with the same access as an existing one, by editing
# the encrypted secrets/ntfy-auth.age. Run it on the desktop, from the
# Nix-forge checkout, as yourself:
#   bash tools/ntfy-add-topic.sh overnight          # copies deploy's access
#   bash tools/ntfy-add-topic.sh overnight backup   # copies backup's access
# It reads the live, decrypted file /run/agenix/ntfy-auth through pkexec (one
# password prompt), copies every "user:<like>:permission" entry to the new
# topic, and encrypts the result to the recipients in secrets/secrets.nix.
# Only the access entries are shown; passwords and tokens never print.
# Then commit and push secrets/ntfy-auth.age as usual.
set -euo pipefail

topic="${1:?usage: ntfy-add-topic.sh <new-topic> [topic-to-copy]}"
like="${2:-deploy}"
[[ "$topic" =~ ^[A-Za-z0-9_-]+$ ]] || { echo "topic: letters, digits, - and _ only" >&2; exit 1; }

root="$(git rev-parse --show-toplevel)"
target="$root/secrets/ntfy-auth.age"
[[ -f "$target" ]] || { echo "no $target; run this inside Nix-forge" >&2; exit 1; }

# The desktop has no python3 (and may lack age): borrow both from nixpkgs
# for this one run (nothing is installed for good).
if ! command -v python3 >/dev/null || ! command -v age >/dev/null; then
  [[ -z "${NTFY_TOPIC_IN_NIX_SHELL:-}" ]] || { echo "python3 or age still missing inside nix shell" >&2; exit 1; }
  echo "Getting python3 and age from nixpkgs for this run..."
  NTFY_TOPIC_IN_NIX_SHELL=1 exec nix shell nixpkgs#python3 nixpkgs#age --command bash "$0" "$@"
fi

mapfile -t recipients < <(grep -o 'ssh-ed25519 [A-Za-z0-9+/=]*' "$root/secrets/secrets.nix" | sort -u)
((${#recipients[@]} > 0)) || { echo "no recipients found in secrets/secrets.nix" >&2; exit 1; }

work="$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/ntfy-topic.XXXXXX")"
chmod 700 "$work"
trap 'rm -rf "$work"' EXIT

pkexec cat /run/agenix/ntfy-auth >"$work/plain"

# Copy each "<user>:<like>:<perm>" entry to "<user>:<topic>:<perm>", right
# after the original and with the same separator, unless it is there already.
python3 - "$work/plain" "$work/new" "$like" "$topic" <<'PY'
import re, sys
src, dst, like, topic = sys.argv[1:]
text = open(src).read()
pat = re.compile(r'(?P<user>[A-Za-z0-9_*.-]+):' + re.escape(like) + r':(?P<perm>[a-z-]+)(?P<sep>[,;\s])?')
added = []
def add(m):
    entry = f"{m['user']}:{topic}:{m['perm']}"
    if entry in text:
        return m.group(0)
    added.append(entry)
    sep = m['sep'] if m['sep'] in (',', ';') else ','
    return f"{m['user']}:{like}:{m['perm']}{sep}{entry}{m['sep'] or ''}"
new = pat.sub(add, text)
if not pat.search(text):
    sys.exit(f"no 'user:{like}:permission' entry found, so nothing changed. If the access list uses a * wildcard, '{topic}' may already work: send a test message.")
open(dst, 'w').write(new)
print("added:", ", ".join(added) if added else f"nothing, '{topic}' already has these entries")
PY

if cmp -s "$work/plain" "$work/new"; then
  echo "RESULT: no change"
  exit 0
fi
args=()
for r in "${recipients[@]}"; do args+=(-r "$r"); done
age "${args[@]}" -o "$work/out.age" "$work/new"
mv "$work/out.age" "$target"
echo "RESULT: secrets/ntfy-auth.age updated. Next: git add secrets/ntfy-auth.age && git commit -m 'ntfy: add $topic topic' && git push"
