"""Stand-in check for configure.py: a small server plays the agent server, with
the behaviour seen on Agent Canvas 1.54.0 (a duplicate MCP server is a 409, a
settings PATCH merges the *_diff objects)."""

import json
import os
import pathlib
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from unittest import mock

import configure


def fresh_settings():
    return {
        "agent_settings": {"llm": {}, "tools": [], "mcp_config": {}},
        "conversation_settings": {"confirmation_mode": True, "security_analyzer": "llm"},
        "misc_settings": {},
    }


class Server(ThreadingHTTPServer):
    def __init__(self):
        super().__init__(("127.0.0.1", 0), Handler)
        self.settings = fresh_settings()
        self.calls = []


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, body, status=200):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def body(self):
        length = int(self.headers.get("Content-Length") or 0)
        return json.loads(self.rfile.read(length)) if length else None

    def do_GET(self):
        self.server.calls.append(("GET", self.path))
        if self.path == "/api/settings":
            return self.reply(self.server.settings)
        self.reply({})

    def do_PATCH(self):
        body = self.body()
        self.server.calls.append(("PATCH", self.path))
        if self.path == "/api/settings":
            agent = body.get("agent_settings_diff", {})
            self.server.settings["agent_settings"]["llm"].update(agent.get("llm", {}))
            self.server.settings["agent_settings"]["tools"] = [
                {"name": t["name"], "params": t.get("params")} for t in agent.get("tools", [])
            ]
            self.server.settings["conversation_settings"].update(body.get("conversation_settings_diff", {}))
            for key, value in body.get("misc_settings_diff", {}).items():
                self.server.settings["misc_settings"].setdefault(key, {}).update(value)
            return self.reply(self.server.settings)
        key = self.path.rsplit("/", 1)[1]
        servers = self.server.settings["agent_settings"]["mcp_config"]
        servers[key].update({k: v for k, v in body.items() if v is not None})
        self.reply(self.server.settings)

    def do_POST(self):
        body = self.body()
        self.server.calls.append(("POST", self.path))
        if self.path.startswith("/api/settings/mcp/"):
            key = self.path.rsplit("/", 1)[1]
            servers = self.server.settings["agent_settings"]["mcp_config"]
            if key in servers:
                return self.reply({"detail": f"MCP server '{key}' already exists"}, 409)
            servers[key] = dict(body, enabled=True)
            return self.reply(self.server.settings, 201)
        self.reply({})

    def do_DELETE(self):
        self.server.calls.append(("DELETE", self.path))
        key = self.path.rsplit("/", 1)[1]
        self.server.settings["agent_settings"]["mcp_config"].pop(key, None)
        self.reply(self.server.settings)


class Configure(unittest.TestCase):
    def setUp(self):
        self.server = Server()
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        key = pathlib.Path(tmp.name) / "model.key"
        key.write_text("model-secret\n")
        self.env = {
            "OPENHANDS_URL": f"http://127.0.0.1:{self.server.server_port}",
            "LOCAL_BACKEND_API_KEY": "k",
            "MODEL_KEY_FILE": str(key),
            "MODEL": "openai/m",
            "MODEL_BASE_URL": "http://model/v1",
        }

    def run_main(self, **extra):
        with mock.patch.dict(os.environ, {**self.env, **extra}, clear=False):
            os.environ.pop("PHONE_HOST", None) if "PHONE_HOST" not in extra else None
            configure.main()

    def convo(self):
        return self.server.settings["conversation_settings"]

    def mcp(self):
        return self.server.settings["agent_settings"]["mcp_config"]

    # -- no prompts (Dec 14 2026: Riley's pick; the container's walls are the limit)
    def test_it_never_asks_before_an_action(self):
        self.run_main()
        self.assertIs(self.convo()["confirmation_mode"], False)
        self.assertEqual(self.convo()["security_analyzer"], "none")

    def test_a_setting_put_back_to_asking_is_noticed(self):
        want = configure.wanted("openai/m", "http://model/v1", "k")
        settings = fresh_settings()
        settings["agent_settings"]["llm"] = dict(want["agent_settings_diff"]["llm"])
        settings["agent_settings"]["tools"] = [
            {"name": t["name"], "params": t.get("params")} for t in want["agent_settings_diff"]["tools"]
        ]
        settings["misc_settings"] = {
            "telemetry": {"consent": "denied"},
            "app_preferences": {"user_consents_to_analytics": False},
        }
        settings["conversation_settings"] = {"confirmation_mode": False, "security_analyzer": "none"}
        self.assertEqual(configure.differences(settings, want), [])
        settings["conversation_settings"]["confirmation_mode"] = True
        self.assertIn("confirmation_mode", configure.differences(settings, want))

    # -- the phone tools (mobile-mcp over ssh to the phone gate), as in the night copy.
    # They are one MCP server with a name that is plainly ours; no other entry is
    # ever added, changed or removed (a server Riley adds on the page stays his).
    OURS = "nixforge-phone"

    def theirs(self):
        """Servers the user added on the page, one of them named like the night copy's."""
        self.mcp().update({
            "mobile": {"transport": "stdio", "command": "my-own-mobile", "args": ["x"], "enabled": True},
            "github": {"transport": "http", "url": "https://example.invalid/mcp", "enabled": True},
        })
        return json.loads(json.dumps(self.mcp()))

    def test_the_phone_tools_are_added_under_our_own_name_when_a_host_is_given(self):
        self.run_main(PHONE_HOST="phone-host")
        self.assertEqual(self.mcp()[self.OURS]["command"], "ssh")
        self.assertEqual(self.mcp()[self.OURS]["args"], ["phone-host", "mobile"])
        self.assertEqual(self.mcp()[self.OURS]["transport"], "stdio")
        self.assertNotIn("mobile", self.mcp())

    def test_running_twice_updates_instead_of_failing(self):
        self.run_main(PHONE_HOST="phone-host")
        self.run_main(PHONE_HOST="other-host")
        self.assertEqual(self.mcp()[self.OURS]["args"], ["other-host", "mobile"])

    def test_no_phone_host_means_no_phone_tools_and_our_old_entry_goes(self):
        self.run_main()
        self.assertEqual(self.mcp(), {})
        self.run_main(PHONE_HOST="phone-host")
        self.run_main()
        self.assertEqual(self.mcp(), {})

    def test_a_server_the_user_added_is_never_touched_when_ours_is_added_updated_or_removed(self):
        before = self.theirs()
        self.run_main(PHONE_HOST="phone-host")
        self.run_main(PHONE_HOST="other-host")
        self.run_main()
        self.assertEqual(self.mcp(), before)
        self.assertNotIn(("DELETE", "/api/settings/mcp/mobile"), self.server.calls)
        self.assertNotIn(("PATCH", "/api/settings/mcp/mobile"), self.server.calls)
        self.assertNotIn(("POST", "/api/settings/mcp/mobile"), self.server.calls)

    def test_a_user_s_server_named_mobile_does_not_count_as_ours_when_checking(self):
        want_on = configure.wanted("openai/m", "http://model/v1", "k", phone_host="phone-host")
        want_off = configure.wanted("openai/m", "http://model/v1", "k")
        settings = fresh_settings()
        settings["agent_settings"]["mcp_config"] = {"mobile": {"command": "my-own-mobile", "args": ["x"]}}
        self.assertIn("phone tools", configure.differences(settings, want_on))  # ours is missing
        settings["agent_settings"]["mcp_config"][self.OURS] = {"transport": "stdio", "command": "ssh", "args": ["phone-host", "mobile"]}
        self.assertNotIn("phone tools", configure.differences(settings, want_on))
        # with the phone tools off, only ours being there is a difference
        self.assertIn("phone tools", configure.differences(settings, want_off))
        del settings["agent_settings"]["mcp_config"][self.OURS]
        self.assertNotIn("phone tools", configure.differences(settings, want_off))

    def test_an_mcp_server_that_did_not_save_is_reported(self):
        want = configure.wanted("openai/m", "http://model/v1", "k", phone_host="phone-host")
        self.assertIn("phone tools", configure.differences(fresh_settings(), want))

if __name__ == "__main__":
    unittest.main()
