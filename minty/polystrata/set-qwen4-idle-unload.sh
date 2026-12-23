#!/usr/bin/env bash
# Sets how long Qwen4 stays loaded on Minty's PolyStrata with no requests
# ("idle_unload_s") in every live Qwen4 config, keeps a copy of each file
# first, then restarts PolyStrata so the new value is used. Other models
# (Qwen3.6, Flint) are not touched. Run it on Minty, as yourself:
#   bash ~/Nix-forge/minty/polystrata/set-qwen4-idle-unload.sh        # 120 s
#   bash ~/Nix-forge/minty/polystrata/set-qwen4-idle-unload.sh 600    # another value
# Riley's pick, confirmed Dec 23 2026: 120 s (2 min). It replaces the 240 s of Dec 9.
set -euo pipefail

secs="${1:-120}"
[[ "$secs" =~ ^[0-9]+$ ]] || { echo "RESULT: failed: seconds must be a whole number, got '$secs'"; exit 1; }
dir="$HOME/polystrata/PolyStrata/terminal"
backup="$HOME/polystrata/config-backup"
stamp="pre-idle${secs}-$(date +%Y-%m-%d)"

shopt -s nullglob
files=("$dir"/strata-qwen4*.json)
((${#files[@]})) || { echo "RESULT: failed: no live Qwen4 config (strata-qwen4*.json) in $dir"; exit 1; }

# Don't restart PolyStrata under a running overnight task.
if systemctl --user is-active --quiet overnight-agent 2>/dev/null; then
  echo "RESULT: failed: the overnight agent is running; run this again when it has stopped"
  exit 1
fi

mkdir -p "$backup"
echo "== Qwen4 configs ($secs s)"
for f in "${files[@]}"; do
  name="$(basename "$f")"
  [[ -e "$backup/$name.$stamp" ]] || cp -p "$f" "$backup/$name.$stamp"
  python3 -I - "$f" "$secs" <<'PY'
import json, re, sys
path, secs = sys.argv[1], int(sys.argv[2])
text = open(path, encoding="utf-8").read()
old = json.loads(text).get("idle_unload_s")
key = re.compile(r'("idle_unload_s"\s*:\s*)(-?[0-9.eE+]+)')
if len(key.findall(text)) == 1:
    new = key.sub(lambda m: m.group(1) + str(secs), text)     # keeps the file's own layout
else:
    data = json.loads(text); data["idle_unload_s"] = secs
    new = json.dumps(data, indent=2) + "\n"
assert json.loads(new)["idle_unload_s"] == secs
open(path, "w", encoding="utf-8").write(new)
print(f"OK   {path.rsplit('/', 1)[-1]}: {old} -> {secs}")
PY
done
echo "OK   copies of the old files: $backup/*.$stamp"

# A start-script flag would override every config's value.
if grep -qs -- '--idle-unload' "$HOME/polystrata/start-polystrata.sh"; then
  echo "WARN start-polystrata.sh passes --idle-unload, which overrides the configs: $(grep -o -- '--idle-unload[ =][0-9.]*' "$HOME/polystrata/start-polystrata.sh" | head -1)"
fi

echo "== restart PolyStrata"
since="$(date '+%Y-%m-%d %H:%M:%S')"
systemctl --user restart polystrata
for _ in $(seq 1 60); do
  journalctl --user -u polystrata --since "$since" --no-pager -o cat 2>/dev/null |
    grep -q 'unloads after' && break
  sleep 2
done
line="$(journalctl --user -u polystrata --since "$since" --no-pager -o cat 2>/dev/null | grep 'unloads after' | tail -1)"
echo "     log: ${line:-no 'unloads after' line yet (it prints once a model with an idle value is loaded)}"
echo "RESULT: OK, Qwen4 unloads after $secs s idle (${#files[@]} configs)"
