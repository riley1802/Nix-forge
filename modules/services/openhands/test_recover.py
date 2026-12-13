"""Stand-in check for recover.py: a small server plays the agent server."""

import json
import pathlib
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

import recover

FULL = (
    "litellm.BadRequestError: request exceeds the context window: prompt "
    "(262200 tokens) leaves no room to answer in the context (262144)"
)


class Server(ThreadingHTTPServer):
    def __init__(self):
        super().__init__(("127.0.0.1", 0), Handler)
        self.chats = {}  # id -> (status, [error details, oldest first])
        self.posts = []
        self.keys = []


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, body):
        data = json.dumps(body).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        self.server.keys.append(self.headers.get("X-Session-API-Key"))
        url = urlsplit(self.path)
        query = parse_qs(url.query)
        if url.path == "/api/conversations/search":
            wanted = query.get("status", [None])[0]
            items = [
                {"id": chat, "execution_status": status}
                for chat, (status, _) in self.server.chats.items()
                if wanted in (None, status)
            ]
            return self.reply({"items": items, "next_page_id": None})
        chat = url.path.split("/")[3]
        events = [
            {"kind": "ConversationErrorEvent", "detail": detail}
            for detail in self.server.chats[chat][1]
        ]
        events.append({"kind": "MessageEvent"})
        if query.get("sort_order") == ["TIMESTAMP_DESC"]:
            events.reverse()
        self.reply({"items": events, "next_page_id": None})

    def do_POST(self):
        self.server.posts.append(self.path)
        self.reply({"success": True})


class RecoverTest(unittest.TestCase):
    def setUp(self):
        self.server = Server()
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        state = tempfile.TemporaryDirectory()
        self.addCleanup(state.cleanup)
        self.state = pathlib.Path(state.name) / "counts.json"
        self.url = f"http://127.0.0.1:{self.server.server_address[1]}"

    def sweep(self):
        recover.sweep(self.url, "secret-key", self.state)

    def test_full_context_is_condensed_then_run(self):
        self.server.chats = {"a": ("error", [FULL])}
        self.sweep()
        self.assertEqual(
            self.server.posts,
            ["/api/conversations/a/condense", "/api/conversations/a/run"],
        )
        self.assertEqual(set(self.server.keys), {"secret-key"})

    def test_other_errors_are_left_alone(self):
        self.server.chats = {"a": ("error", ["LLM request timed out"])}
        self.sweep()
        self.assertEqual(self.server.posts, [])

    def test_only_the_newest_error_counts(self):
        self.server.chats = {"a": ("error", [FULL, "LLM request timed out"])}
        self.sweep()
        self.assertEqual(self.server.posts, [])

    def test_chats_not_in_error_are_left_alone(self):
        self.server.chats = {"a": ("finished", [FULL])}
        self.sweep()
        self.assertEqual(self.server.posts, [])

    def test_gives_up_after_three_times_per_chat(self):
        self.server.chats = {"a": ("error", [FULL])}
        for _ in range(5):
            self.sweep()
        self.assertEqual(len(self.server.posts), 6)
        self.server.chats["b"] = ("error", [FULL])
        self.sweep()
        self.assertEqual(self.server.posts[-1], "/api/conversations/b/run")

    def test_server_down_is_quiet(self):
        recover.sweep("http://127.0.0.1:1", "secret-key", self.state)
        self.assertEqual(self.server.posts, [])


if __name__ == "__main__":
    unittest.main()
