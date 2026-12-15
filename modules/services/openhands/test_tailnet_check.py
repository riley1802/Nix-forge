"""Stand-ins for tailnet-check.sh (a fake `tailscale`) and ntfy-alert.sh (a local
server playing ntfy)."""

import http.server
import json
import os
import pathlib
import stat
import subprocess
import sys
import tempfile
import threading
import unittest

HERE = pathlib.Path(__file__).resolve().parent
CHECK = HERE / "tailnet-check.sh"
ALERT = HERE / "ntfy-alert.sh"


class Check(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = pathlib.Path(tmp.name)

    def fake_tailscale(self, answers):
        """`tailscale ip -4` answers from the list, one per call; the last repeats.
        An answer of None is the error tailscale gives before it has an address."""
        (self.dir / "answers.json").write_text(json.dumps(answers))
        (self.dir / "n").write_text("0")
        script = self.dir / "tailscale"
        script.write_text(
            f"#!{sys.executable}\n"  # no /usr/bin/env in the Nix sandbox
            
            "import json, pathlib, sys\n"
            f"d = pathlib.Path({str(self.dir)!r})\n"
            "a = json.loads((d / 'answers.json').read_text()); n = int((d / 'n').read_text())\n"
            "(d / 'n').write_text(str(n + 1)); v = a[min(n, len(a) - 1)]\n"
            "assert sys.argv[1:] == ['ip', '-4'], sys.argv\n"
            "if v is None:\n    print('Tailscale is stopped.', file=sys.stderr); sys.exit(1)\n"
            "print(v)\n"
        )
        script.chmod(script.stat().st_mode | stat.S_IXUSR)

    def run_check(self, expected="100.84.132.3", wait="3"):
        env = {**os.environ, "PATH": f"{self.dir}:{os.environ['PATH']}", "EXPECTED_IP": expected,
               "WAIT_SECONDS": wait, "RETRY_EVERY": "1"}
        return subprocess.run(["bash", str(CHECK)], env=env, capture_output=True, text=True, timeout=30)

    def test_the_matching_address_is_green(self):
        self.fake_tailscale(["100.84.132.3"])
        done = self.run_check()
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn("100.84.132.3", done.stdout)

    def test_a_different_address_is_red_and_says_both_and_what_to_change(self):
        self.fake_tailscale(["100.99.1.2"])
        done = self.run_check()
        self.assertEqual(done.returncode, 1)
        for needle in ("100.84.132.3", "100.99.1.2", "wall.desktopTailnetIp", "SearXNG"):
            self.assertIn(needle, done.stderr)

    def test_tailscale_still_starting_up_is_waited_for(self):
        self.fake_tailscale([None, None, "100.84.132.3"])
        self.assertEqual(self.run_check(wait="10").returncode, 0)

    def test_tailscale_that_never_answers_is_red_too(self):
        self.fake_tailscale([None])
        done = self.run_check(wait="2")
        self.assertEqual(done.returncode, 1)
        self.assertIn("does not answer", done.stderr)

    def test_a_missing_expected_address_is_refused(self):
        self.fake_tailscale(["100.84.132.3"])
        self.assertNotEqual(self.run_check(expected="").returncode, 0)


class Ntfy(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()
        self.server.posts.append((self.path, self.headers.get("Authorization"), self.headers.get("Title"), body))
        self.send_response(200)
        self.end_headers()


class Alert(unittest.TestCase):
    def setUp(self):
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Ntfy)
        self.server.posts = []
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.token = pathlib.Path(tmp.name) / "ntfy-passwords"
        self.token.write_text("apps_user = apps\napps_token = tk_SECRET\n")

    def run_alert(self, *args, token=True):
        env = {**os.environ, "NTFY_URL": f"http://127.0.0.1:{self.server.server_port}", "NTFY_TOPIC": "overnight",
               "NTFY_TOKEN_FILE": str(self.token if token else self.token.parent / "nope")}
        return subprocess.run(["bash", str(ALERT), *args], env=env, capture_output=True, text=True, timeout=30)

    def test_it_posts_the_title_and_message_with_the_token(self):
        done = self.run_alert("OpenHands: tailnet address", "it changed")
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(self.server.posts, [("/overnight", "Bearer tk_SECRET", "OpenHands: tailnet address", "it changed")])

    def test_the_token_is_never_printed(self):
        done = self.run_alert("t", "m")
        self.assertNotIn("tk_SECRET", done.stdout + done.stderr)

    def test_no_token_is_an_error_not_a_silent_success(self):
        done = self.run_alert("t", "m", token=False)
        self.assertNotEqual(done.returncode, 0)
        self.assertEqual(self.server.posts, [])


if __name__ == "__main__":
    unittest.main()
