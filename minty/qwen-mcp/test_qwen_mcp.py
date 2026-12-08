"""Offline tests for qwen_mcp.py: the one-account lock and the three tools.

No GitHub, PolyStrata or Qwen Code needed: they are faked. Run from this
folder with the install's Python:
  ~/.local/lib/qwen-mcp/venv/bin/python -I test_qwen_mcp.py
Prints PASS/FAIL per check and ends with RESULT.
"""

from __future__ import annotations

import asyncio
import json
import os
import stat
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent
TMP = Path(tempfile.mkdtemp(prefix="qwen-mcp-test-"))
(TMP / "conf").mkdir()
for name, value in {"github-client-id": "Ov23liTEST", "github-client-secret": "s", "jwt-signing-key": "k" * 32}.items():
    (TMP / "conf" / name).write_text(value)
(TMP / "home/.config/polystrata").mkdir(parents=True)
(TMP / "home/.config/polystrata/api-key").write_text("test-key")
(TMP / "ws/sub").mkdir(parents=True)
(TMP / "outside").mkdir()

seen = {}


class FakePolyStrata(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def _send(self, body):
        data = json.dumps(body).encode()
        self.send_response(200)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        seen["auth_get"] = self.headers.get("Authorization")
        self._send({"data": [{"id": "qwen4-35b-a3b-ista-iq3xxs-q8t"}, {"id": "qwen3.6-35b-a3b-ud-q3_k_m"}]})

    def do_POST(self):
        seen["auth_post"] = self.headers.get("Authorization")
        seen["body"] = json.loads(self.rfile.read(int(self.headers["content-length"])))
        self._send({"choices": [{"message": {"content": "pong"}, "finish_reason": "stop"}],
                    "usage": {"prompt_tokens": 5, "completion_tokens": 1}})


srv = HTTPServer(("127.0.0.1", 0), FakePolyStrata)
threading.Thread(target=srv.serve_forever, daemon=True).start()

# A fake `qwen` that records its arguments and folder, then answers like -o json.
fake_bin = TMP / "bin"
fake_bin.mkdir()
fake_qwen = fake_bin / "qwen"
fake_qwen.write_text(
    "#!/usr/bin/env python3\n"
    "import json, os, sys\n"
    f"open({str(TMP / 'qwen-args.json')!r}, 'w').write(json.dumps({{'args': sys.argv[1:], 'cwd': os.getcwd()}}))\n"
    "print(json.dumps([{'type': 'system'}, {'type': 'result', 'is_error': False, 'duration_ms': 12, 'result': 'read it'}]))\n"
)
fake_qwen.chmod(fake_qwen.stat().st_mode | stat.S_IEXEC)

os.environ.update(
    HOME=str(TMP / "home"),
    QWEN_MCP_CONF=str(TMP / "conf"),
    QWEN_MCP_ALLOWED_GITHUB_IDS="219228115",
    QWEN_MCP_POLYSTRATA_URL=f"http://127.0.0.1:{srv.server_port}",
    QWEN_MCP_WORKSPACES=str(TMP / "ws"),
    PATH=f"{fake_bin}:{os.environ['PATH']}",
    NO_PROXY="*",
)
os.environ.pop("HTTPS_PROXY", None)
os.environ.pop("HTTP_PROXY", None)
sys.path.insert(0, str(HERE))

import qwen_mcp  # noqa: E402
from fastmcp import Client  # noqa: E402
from fastmcp.server.auth.auth import AccessToken  # noqa: E402
from fastmcp.server.auth.providers.github import GitHubProvider  # noqa: E402

failures = 0


def check(name: str, ok: bool, detail: str = "") -> None:
    global failures
    print(("PASS " if ok else "FAIL ") + name + (f" ({detail})" if detail and not ok else ""))
    failures += 0 if ok else 1


async def gate_tests() -> None:
    auth = qwen_mcp.build_auth()
    who = {}

    async def fake_upstream(self, token):
        if token == "bad":
            return None
        return AccessToken(token=token, client_id="x", scopes=["read:user"], expires_at=None,
                           claims={"sub": who["id"], "login": who["login"]})

    original = GitHubProvider.load_access_token
    GitHubProvider.load_access_token = fake_upstream
    try:
        who.update(id="219228115", login="riley1802")
        check("lock lets Riley's account in", await auth.verify_token("t") is not None)
        (TMP / "conf" / "lock-test").write_text("")
        check("lock test refuses even Riley's account", await auth.verify_token("t") is None)
        (TMP / "conf" / "lock-test").unlink()
        check("after the lock test Riley's account works again", await auth.verify_token("t") is not None)
        who.update(id="1", login="riley1802")
        check("lock refuses another account using Riley's login name", await auth.verify_token("t") is None)
        who.update(id="583231", login="octocat")
        check("lock refuses a stranger's account", await auth.verify_token("t") is None)
        check("lock refuses a token GitHub rejects", await auth.verify_token("bad") is None)
    finally:
        GitHubProvider.load_access_token = original

    os.environ["QWEN_MCP_ALLOWED_GITHUB_IDS"] = ""
    try:
        qwen_mcp.allowed_ids()
        check("refuses to start with no allowed account", False)
    except SystemExit:
        check("refuses to start with no allowed account", True)
    os.environ["QWEN_MCP_ALLOWED_GITHUB_IDS"] = "219228115"


async def tool_tests() -> None:
    async with Client(qwen_mcp.make_server(None)) as c:
        names = sorted(t.name for t in await c.list_tools())
        check("three tools listed", names == ["ask_qwen", "minty_status", "qwen_code"], str(names))

        r = await c.call_tool("ask_qwen", {"prompt": "ping", "model": "prose"})
        text = r.content[0].text
        check("ask_qwen returns the answer", text.startswith("pong"), text)
        check("ask_qwen picks the prose model", seen["body"]["model"] == "qwen3.6-35b-a3b-ud-q3_k_m")
        check("ask_qwen sends the PolyStrata key", seen.get("auth_post") == "Bearer test-key")

        r = await c.call_tool("qwen_code", {"task": "what is here", "folder": "sub"})
        rec = json.loads((TMP / "qwen-args.json").read_text())
        check("qwen_code returns Qwen Code's result", r.content[0].text.startswith("read it"))
        check("qwen_code runs in plan mode", rec["args"][rec["args"].index("--approval-mode") + 1] == "plan")
        check("qwen_code runs in the asked folder", rec["cwd"] == str((TMP / "ws/sub").resolve()))

        for bad in [str(TMP / "outside"), "../outside", str(TMP / "home/.config/polystrata")]:
            r = await c.call_tool("qwen_code", {"task": "x", "folder": bad}, raise_on_error=False)
            check(f"qwen_code refuses folder {bad}", r.is_error)

        r = await c.call_tool("minty_status", {})
        check("minty_status reports PolyStrata", "PolyStrata: 200, 2 model names" in r.content[0].text, r.content[0].text)


asyncio.run(gate_tests())
asyncio.run(tool_tests())
srv.shutdown()
print("RESULT: all passed" if failures == 0 else f"RESULT: {failures} failed")
sys.exit(1 if failures else 0)
