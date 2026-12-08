#!/usr/bin/env bash
# Installs (or updates) the Qwen connector on Minty: Qwen4, Qwen3.6 and
# read-only Qwen Code as an MCP server that Claude reaches through Tailscale
# Funnel, behind a GitHub sign-in that only lets your account in.
# Run it as yourself, from a Nix-forge clone:
#   bash minty/qwen-mcp/install.sh
# It asks for your password once, through pkexec, to turn on Funnel.
# Safe to run again; it keeps your settings and secrets.
set -euo pipefail

src="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
lib="$HOME/.local/lib/qwen-mcp"
conf="$HOME/.config/qwen-mcp"
unitdir="$HOME/.config/systemd/user"
miss=0
note() { echo "MISS $*"; miss=1; }

echo "== needs"
command -v python3 >/dev/null || { echo "RESULT: python3 missing"; exit 1; }
command -v tailscale >/dev/null || { echo "RESULT: tailscale missing"; exit 1; }
if [[ -s "$HOME/.config/polystrata/api-key" ]]; then echo "OK   PolyStrata key found"; else note "no ~/.config/polystrata/api-key; ask_qwen will fail"; fi

echo "== your files"
mkdir -p "$lib" "$conf" "$unitdir"
chmod 700 "$conf"
install -m 0644 "$src/qwen_mcp.py" "$lib/qwen_mcp.py"
install -m 0644 "$src/test_qwen_mcp.py" "$lib/test_qwen_mcp.py"
install -m 0644 "$src/requirements.txt" "$lib/requirements.txt"
install -m 0755 "$src/qwen-mcp.sh" "$lib/qwen-mcp.sh"
[[ -e "$conf/qwen-mcp.env" ]] || install -m 0644 "$src/qwen-mcp.env.example" "$conf/qwen-mcp.env"
set -a
# shellcheck disable=SC1091
. "$conf/qwen-mcp.env"
set +a
# claude.ai only connects to port 443 (Anthropic, claude-ai-mcp issue 1155),
# so an address from the first install (:8443) moves to 443.
if grep -q '^QWEN_MCP_PUBLIC_URL=.*:8443$' "$conf/qwen-mcp.env"; then
  sed -i 's|^\(QWEN_MCP_PUBLIC_URL=.*\):8443$|\1|' "$conf/qwen-mcp.env"
  echo "OK   address moved from port 8443 to 443 in $conf/qwen-mcp.env (Claude only connects to 443)"
  set -a
  # shellcheck disable=SC1091
  . "$conf/qwen-mcp.env"
  set +a
fi
port="${QWEN_MCP_PORT:-8096}"
public="${QWEN_MCP_PUBLIC_URL:-https://rileys-minty.taile9f484.ts.net}"
public="${public%/}"
hostport="${public#https://}"
hostport="${hostport%%/*}"
if [[ "$hostport" == *:* ]]; then fport="${hostport##*:}"; else fport=443; fi
if [[ ! -s "$conf/jwt-signing-key" ]]; then
  (umask 077 && head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' >"$conf/jwt-signing-key")
  echo "OK   new sign-in signing key in $conf/jwt-signing-key"
fi
chmod 600 "$conf/jwt-signing-key"
install -m 0644 "$src/systemd/qwen-mcp.service" "$unitdir/qwen-mcp.service"
systemctl --user daemon-reload
echo "OK   $lib, $conf, user unit qwen-mcp.service"

echo "== Python packages"
[[ -x "$lib/venv/bin/python" ]] || python3 -m venv "$lib/venv"
"$lib/venv/bin/pip" install -q --upgrade pip >/dev/null
"$lib/venv/bin/pip" install -q -r "$lib/requirements.txt"
echo "OK   fastmcp $("$lib/venv/bin/python" -c 'import fastmcp; print(fastmcp.__version__)')"

echo "== offline tests (lock and tools, nothing real is called)"
if out="$(cd "$lib" && "$lib/venv/bin/python" -I test_qwen_mcp.py 2>/dev/null)"; then
  echo "OK   $(grep -c '^PASS' <<<"$out") offline checks passed"
else
  grep -E '^(FAIL|RESULT)' <<<"$out" || true
  note "offline tests failed; run: cd $lib && venv/bin/python -I test_qwen_mcp.py"
fi

echo "== GitHub sign-in app"
if [[ -s "$conf/github-client-id" && -s "$conf/github-client-secret" ]]; then
  echo "OK   Client ID and secret saved"
  have_app=1
else
  have_app=0
  echo "NEXT GitHub app not saved yet. Create it (see the guide), then run:"
  echo "       bash $src/save-github-app.sh"
  echo "     Its callback URL is: $public/auth/callback"
fi

echo "== start"
systemctl --user enable qwen-mcp.service >/dev/null 2>&1
if [[ "$have_app" == 1 ]]; then
  systemctl --user restart qwen-mcp.service
  code=000
  for _ in $(seq 20); do
    code="$(curl -s -o /dev/null -m 3 -w '%{http_code}' -X POST "http://127.0.0.1:$port/mcp" || true)"
    [[ "$code" == 401 ]] && break
    sleep 1
  done
  if [[ "$code" == 401 ]]; then
    echo "OK   connector up, refuses calls without sign-in (401)"
  else
    note "connector answered $code (expected 401); see: journalctl --user -u qwen-mcp -n 50"
  fi
else
  echo "SKIP not started until the GitHub app is saved"
fi

echo "== Funnel (asks for your password)"
# Only this one port goes public. Refuse if something else uses it; the one
# exception is the old 443 route to 127.0.0.1:7860, which nothing answers.
status="$(tailscale serve status --json 2>/dev/null || echo '{}')"
listen7860="$(ss -ltnH 'sport = :7860' 2>/dev/null | head -1)"
plan="$(python3 - "$status" "$fport" "$port" "$listen7860" <<'PY'
import json, sys
st, fport, port, listen7860 = json.loads(sys.argv[1] or "{}"), sys.argv[2], sys.argv[3], sys.argv[4]
ours = ("http://127.0.0.1:" + port, "http://localhost:" + port)
state = "free"
for hp, web in (st.get("Web") or {}).items():
    p = hp.rsplit(":", 1)[-1]
    for h in (web.get("Handlers") or {}).values():
        target = h.get("Proxy", "").rstrip("/")
        if target in ours and p != fport:
            print("OLD " + p)  # an earlier Funnel port for the connector
        elif p == fport and target not in ours:
            if target == "http://127.0.0.1:7860" and not listen7860 and state == "free":
                state = "stale"
            else:
                state = "taken " + (target or json.dumps(h))
print("STATE " + state)
PY
)"
state="$(sed -n 's/^STATE //p' <<<"$plan")"
old_ports="$(sed -n 's/^OLD //p' <<<"$plan" | tr '\n' ' ')"
if [[ "$state" == taken* ]]; then
  note "port $fport already serves ${state#taken }; nothing changed"
else
  cmds=""
  for p in $old_ports; do
    cmds+="tailscale funnel --https=$p off; "
    echo "OK   turning off the connector's old Funnel port $p"
  done
  if [[ "$state" == stale ]]; then
    cmds+="tailscale serve --https=$fport off; "
    echo "OK   removing the old port $fport route to 127.0.0.1:7860 (nothing answers there)"
  fi
  cmds+="tailscale funnel --bg --https=$fport http://127.0.0.1:$port"
  # If Funnel isn't allowed for Minty yet, Tailscale prints a link here: open
  # it and allow Funnel, and this goes on by itself (2 minutes at most).
  if timeout 120 pkexec sh -c "$cmds"; then
    echo "OK   Funnel on $public"
  else
    note "Funnel isn't on. If a link was printed above, open it, allow Funnel for Minty, then run install.sh again"
  fi
fi
tailscale funnel status 2>/dev/null | sed -n '1,8p' || true

if [[ "$have_app" == 1 && "$miss" == 0 ]]; then
  echo "RESULT: installed. Add the connector in Claude with this URL: $public/mcp"
elif [[ "$have_app" == 0 ]]; then
  echo "RESULT: installed, waiting for the GitHub app (NEXT line above)"
else
  echo "RESULT: installed, but a check failed (see MISS lines)"
fi
