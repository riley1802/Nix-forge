"""The small host scripts against stand-ins: the SSH gate, Minty's start
signal and openhands-keys.

Run: python3 test_host.py
"""

import os
import pathlib
import shutil
import subprocess
import tempfile
import unittest

HERE = pathlib.Path(__file__).resolve().parent
GATE = HERE / "gate.sh"
KEYS = HERE.parent / "keys.sh"
TOKEN = HERE / "token.sh"

# A token's rights come from its name: READONLY ones may not write, NO_ISSUES
# ones have no Issues permission, and GitHub does not know UNKNOWN ones.
FAKE_GH = """
has() { [[ " $1 " == *" $GH_TOKEN "* ]]; }
if has "$UNKNOWN"; then echo "gh: Bad credentials (HTTP 401)" >&2; exit 1; fi
if [[ "$*" == */issues* ]] && has "$NO_ISSUES"; then
  echo "gh: Resource not accessible by personal access token (HTTP 403)" >&2; exit 1
fi
if [[ "$*" == *"-X POST"* ]]; then
  cat >/dev/null
  if has "$READONLY"; then echo "gh: Resource not accessible (HTTP 403)" >&2; else echo "gh: Validation Failed (HTTP 422)" >&2; fi
  exit 1
fi
echo "{}"
"""
# In the flake check the Minty script is copied next to these; in the repo it
# lives under minty/.
TRIGGER = pathlib.Path(
    os.environ.get("TRIGGER_SCRIPT")
    or HERE.parents[3] / "minty/overnight-agent/overnight-trigger.sh"
)


class Case(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.tmp = pathlib.Path(temp.name)
        self.bin = self.tmp / "bin"
        self.bin.mkdir()
        self.calls = self.tmp / "calls"
        self.calls.touch()

    def fake(self, name, body):
        path = self.bin / name
        path.write_text(f'#!{shutil.which("bash")}\necho "{name} $*" >>"{self.calls}"\n{body}\n')
        path.chmod(0o755)

    def run_script(self, script, stdin="", **env):
        done = subprocess.run(
            ["bash", str(script)],
            input=stdin,
            env=dict(os.environ, PATH=f"{self.bin}:{os.environ['PATH']}", HOME=str(self.tmp), **env),
            capture_output=True,
            text=True,
            timeout=60,
        )
        self.output = done.stdout + done.stderr
        return done.returncode, done.stdout.strip()


class Gate(Case):
    def gate(self, command, state="inactive"):
        self.fake("systemctl", f"echo {state}")
        return self.run_script(GATE, SSH_ORIGINAL_COMMAND=command, TRIGGER_DIR=str(self.tmp))

    def test_start_leaves_the_signal(self):
        self.assertEqual(self.gate("start")[0], 0, self.output)
        self.assertTrue((self.tmp / "start").exists())
        self.assertEqual(self.gate("status")[1], "running")

    def test_start_during_a_run_leaves_no_second_signal(self):
        code, said = self.gate("start", "activating")
        self.assertEqual(code, 0, self.output)
        self.assertFalse((self.tmp / "start").exists(), said)

    def test_status_follows_the_unit(self):
        self.assertEqual(self.gate("status")[1], "done", self.output)
        self.assertEqual(self.gate("status", "activating")[1], "running")
        self.assertEqual(self.gate("status", "failed")[1], "done")

    def test_anything_else_is_refused(self):
        for command in ("whoami", "", "start; whoami", "status extra"):
            self.assertNotEqual(self.gate(command)[0], 0, command)
        self.assertFalse((self.tmp / "start").exists())
        self.assertNotIn("systemctl", self.calls.read_text())


class Trigger(Case):
    def trigger(self, ssh, **env):
        self.fake("ssh", ssh)
        self.fake("curl", "cat >/dev/null")
        self.fake("xprintidle", "echo 99999999")
        self.fake("pgrep", "exit 1")
        (self.tmp / "token").write_text("ntfy-secret\n")
        (self.tmp / "run").mkdir(exist_ok=True)
        return self.run_script(
            TRIGGER,
            XDG_RUNTIME_DIR=str(self.tmp / "run"),
            NTFY_TOKEN_FILE=str(self.tmp / "token"),
            OVERNIGHT_CONF=str(self.tmp / "none"),
            POLL_SECONDS="0",
            LOST_LIMIT="3",
            STOP_AT="23:59",
            **env,
        )[0]

    def alerts(self):
        return [line for line in self.calls.read_text().splitlines() if line.startswith("curl")]

    def test_starts_once_and_waits_until_done(self):
        rc = self.trigger(
            'case "${@: -1}" in start) echo started ;; status)\n'
            f'  n=$(cat {self.tmp}/n 2>/dev/null || echo 0); echo $((n + 1)) >{self.tmp}/n\n'
            "  if ((n < 2)); then echo running; else echo done; fi ;; esac"
        )
        self.assertEqual(rc, 0, self.output)
        sent = [line.split()[-1] for line in self.calls.read_text().splitlines() if line.startswith("ssh")]
        self.assertEqual(sent, ["start", "status", "status", "status"])
        self.assertTrue((self.tmp / "run/overnight-agent.resuspend-ok").exists())
        self.assertEqual(self.alerts(), [])

    def test_desktop_unreachable_at_start(self):
        self.assertNotEqual(self.trigger("exit 255"), 0)
        self.assertEqual(len(self.alerts()), 1, self.output)
        self.assertNotIn("ntfy-secret", self.output + self.calls.read_text())

    def test_desktop_lost_during_the_night(self):
        rc = self.trigger('[[ "${@: -1}" == start ]] && exit 0; exit 255')
        self.assertNotEqual(rc, 0)
        self.assertEqual(self.calls.read_text().count(" status"), 3, self.output)
        self.assertEqual(len(self.alerts()), 1)


class Keys(Case):
    def setUp(self):
        super().setUp()
        self.state = self.tmp / "openhands"
        (self.state / "day").mkdir(parents=True)
        (self.state / "day/env").write_text("LOCAL_BACKEND_API_KEY=abc\nOH_SECRET_KEY=def\n")

    def keys(self, stdin, ssh="echo the-model-key", readonly="github_pat_READ two r", no_issues="", unknown=""):
        self.fake("id", "echo 0")
        self.fake("chown", "true")
        self.fake("systemctl", "true")
        self.fake("runuser", 'while [[ $1 != -- ]]; do shift; done; shift; exec "$@"')
        self.fake("ssh", ssh)
        self.fake("gh", FAKE_GH)
        # As Nix builds the command: the token checks, then the script.
        script = self.tmp / "openhands-keys"
        script.write_text("set -euo pipefail\n" + TOKEN.read_text() + KEYS.read_text())
        return self.run_script(
            script, stdin=stdin, OPENHANDS_STATE=str(self.state), OWNER_USER="riley",
            READONLY=readonly, NO_ISSUES=no_issues, UNKNOWN=unknown,
        )[0]

    def test_saves_both_tokens_without_showing_them(self):
        self.assertEqual(self.keys("github_pat_WRITE\ngithub_pat_READ\n"), 0, self.output)
        self.assertEqual((self.state / "github-write.token").read_text().strip(), "github_pat_WRITE")
        env = (self.state / "day/env").read_text()
        self.assertIn("GH_TOKEN=github_pat_READ\n", env)
        self.assertIn("LOCAL_BACKEND_API_KEY=abc\n", env)
        self.assertEqual((self.state / "polystrata.key").read_text().strip(), "the-model-key")
        for secret in ("github_pat_WRITE", "github_pat_READ", "the-model-key"):
            self.assertNotIn(secret, self.output + self.calls.read_text())
        for path in ("github-write.token", "day/env", "polystrata.key"):
            self.assertEqual((self.state / path).stat().st_mode & 0o077, 0, path)
        self.assertIn("systemctl restart podman-openhands-day.service", self.calls.read_text())

    def test_enter_keeps_what_is_there(self):
        self.keys("one\ntwo\n")
        self.calls.write_text("")
        self.assertEqual(self.keys("\n\n"), 0, self.output)
        self.assertEqual((self.state / "github-write.token").read_text().strip(), "one")
        self.assertIn("GH_TOKEN=two\n", (self.state / "day/env").read_text())
        self.assertNotIn("restart podman-openhands-day", self.calls.read_text())

    def test_a_token_github_refuses_is_not_saved(self):
        self.assertNotEqual(self.keys("bad\n\n", unknown="bad"), 0)
        self.assertFalse((self.state / "github-write.token").exists(), self.output)

    def test_a_night_token_missing_a_permission_is_not_saved(self):
        self.assertNotEqual(self.keys("w\n\n", no_issues="w"), 0)
        self.assertFalse((self.state / "github-write.token").exists(), self.output)
        self.assertIn("cannot write Issues", self.output)
        self.assertNotIn("cannot write Contents", self.output)

    def test_a_day_token_that_can_write_is_not_saved(self):
        self.assertNotEqual(self.keys("w\nstrong\n"), 0)
        self.assertNotIn("GH_TOKEN=", (self.state / "day/env").read_text())
        self.assertIn("must be read only", self.output)

    def test_enter_checks_the_tokens_already_saved(self):
        self.assertEqual(self.keys("w\nr\n"), 0, self.output)
        self.assertNotEqual(self.keys("\n\n", no_issues="w"), 0, self.output)
        self.assertIn("cannot write Issues", self.output)
        self.assertEqual((self.state / "github-write.token").read_text().strip(), "w")

    def test_minty_asleep_keeps_the_old_key_and_still_takes_tokens(self):
        self.keys("\n\n")
        self.assertEqual(self.keys("w\n\n", ssh="exit 255"), 0, self.output)
        self.assertEqual((self.state / "polystrata.key").read_text().strip(), "the-model-key")
        self.assertEqual((self.state / "github-write.token").read_text().strip(), "w")

    def test_minty_asleep_with_no_key_yet_stops(self):
        self.assertNotEqual(self.keys("w\nr\n", ssh="exit 255"), 0)
        self.assertFalse((self.state / "github-write.token").exists())


if __name__ == "__main__":
    unittest.main()
