#!/usr/bin/env bash
# Run after changing the OpenHands image in openhands.nix. It starts the new
# image with a stand-in model and checks that a web chat still gets the day
# copy's pull request instructions. Only then does it write the image into
# tested-image, which the build requires to match.
#   bash modules/services/openhands/test-image.sh          (Docker)
#   pkexec env CONTAINER=podman bash "$PWD/modules/services/openhands/test-image.sh"
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
run="${CONTAINER:-docker}"
image="$(sed -nE 's/^ *image = "(ghcr[^"]+)";$/\1/p' "$here/openhands.nix")"
[[ -n "$image" ]] || { echo "test-image: no image line in openhands.nix" >&2; exit 1; }
ref="$(sed -E 's/:[^:/@]+@/@/' <<<"$image")"
tmp="$(mktemp -d)"
name="openhands-image-test"
trap '"$run" rm -f "$name" >/dev/null 2>&1; rm -rf "$tmp"' EXIT

fail() { echo "test-image: FAILED: $1" >&2; exit 1; }

# The stand-in model keeps the system prompt it is given. It and the calls below
# run inside the container, so no port on this computer is used.
cat >"$tmp/model.py" <<'PY'
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
class Model(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass
    def do_POST(self):
        req = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if req.get("tools"):
            with open("/tmp/system", "w") as out:
                json.dump([m for m in req["messages"] if m["role"] == "system"], out)
        msg = {"role": "assistant", "content": "ok"}
        body = json.dumps({"id": "x", "object": "chat.completion", "created": 0, "model": req["model"],
            "choices": [{"index": 0, "message": msg, "finish_reason": "stop"}],
            "usage": {"prompt_tokens": 1, "completion_tokens": 1, "total_tokens": 2}}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
ThreadingHTTPServer(("127.0.0.1", 18999), Model).serve_forever()
PY

"$run" rm -f "$name" >/dev/null 2>&1 || true
"$run" run -d --name "$name" \
  -e LOCAL_BACKEND_API_KEY=testkey -e OH_SESSION_API_KEYS_0=testkey \
  -e OH_SECRET_KEY=0123456789abcdef0123456789abcdef -e OH_ENABLE_VSCODE=false \
  -v "$here/day-pull-requests.md:/home/openhands/.agents/skills/pull-requests.md:ro" \
  "$ref" >/dev/null
"$run" exec -i "$name" sh -c 'cat >/tmp/model.py' <"$tmp/model.py"
"$run" exec -d "$name" python3 -I /tmp/model.py

# The web page must still ask for the user's skills.
"$run" exec "$name" sh -c 'grep -rqE "load_user_skills:(!0|true)" /opt/agent-canvas/frontend' ||
  fail "the web page no longer asks for user skills"

api="http://127.0.0.1:8000/api/conversations"
inside() { "$run" exec -i "$name" curl -fsS -m 60 -H 'X-Session-API-Key: testkey' "$@"; }
for _ in $(seq 90); do
  inside "$api/search?limit=1" >/dev/null 2>&1 </dev/null && break
  sleep 2
done
jq -n '{
  agent: {kind: "Agent", llm: {model: "openai/stand-in", base_url: "http://127.0.0.1:18999/v1", api_key: "x"},
          tools: [{name: "terminal"}],
          agent_context: {load_user_skills: true, load_project_skills: true}},
  workspace: {working_dir: "/projects"}, confirmation_policy: {kind: "NeverConfirm"},
  initial_message: {role: "user", content: [{type: "text", text: "hi"}], run: true},
  autotitle: false}' |
  inside -H 'Content-Type: application/json' -d @- "$api" >/dev/null ||
  fail "the agent server would not start a chat"
for _ in $(seq 60); do
  "$run" exec "$name" test -s /tmp/system && break
  sleep 1
done
"$run" exec "$name" grep -q '\.pr-requests' /tmp/system 2>/dev/null ||
  fail "a chat no longer gets the pull request instructions"

printf '%s\n' "$image" >"$here/tested-image"
echo "test-image: passed; wrote tested-image"
