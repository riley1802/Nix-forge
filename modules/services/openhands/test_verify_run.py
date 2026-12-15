"""verify-run.sh (openhands-verify.service) with stand-ins for systemctl, the
verify script and the ntfy alert. Riley's picks, Dec 15 2026: wait while a
night run is going; quiet when every check passes; ntfy on any failure; always
exit 0, so a failed check is never a failed unit.

Run from a folder holding verify-run.sh:
    python3 -B test_verify_run.py
"""

import os
import pathlib
import shutil
import subprocess
import tempfile
import unittest

HERE = pathlib.Path(__file__).resolve().parent
BASH = shutil.which("bash")


def write(path, text, mode=0o755):
    path.write_text(text)
    path.chmod(mode)


class VerifyRun(unittest.TestCase):
    def setUp(self):
        self.tmp = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        self.bin = self.tmp / "bin"
        self.bin.mkdir()
        self.logs = self.tmp / "logs"
        self.pending = self.tmp / "pending"
        self.alerts = self.tmp / "alerts"
        self.ran = self.tmp / "ran"

    def night(self, state):
        write(self.bin / "systemctl", f"#!{BASH}\necho {state}\n")

    def verify(self, body):
        """The stand-in verify script: writes its log (argument 1) and exits."""
        write(self.tmp / "verify.sh", f'echo run >>"{self.ran}"\nlog="$1"\n{body}\n')

    def run_it(self):
        write(self.tmp / "alert.sh", f'printf "%s\\n%s\\n--\\n" "$1" "$2" >>"{self.alerts}"\n')
        env = {
            "PATH": f"{self.bin}{os.pathsep}{os.path.dirname(shutil.which('grep'))}"
            f"{os.pathsep}{os.path.dirname(shutil.which('mv'))}",
            "VERIFY_SCRIPT": str(self.tmp / "verify.sh"),
            "ALERT_SCRIPT": str(self.tmp / "alert.sh"),
            "LOG_DIR": str(self.logs),
            "PENDING": str(self.pending),
        }
        return subprocess.run([BASH, str(HERE / "verify-run.sh")], env=env, capture_output=True, text=True)

    def alerts_sent(self):
        return self.alerts.read_text() if self.alerts.exists() else ""

    def test_waits_while_a_night_run_is_going(self):
        for state in ("active", "activating"):
            self.night(state)
            self.verify('echo "passed: 1   failed: 0" >"$log"')
            r = self.run_it()
            self.assertEqual(r.returncode, 0)
            self.assertTrue(self.pending.exists(), state)
            self.assertFalse(self.ran.exists(), f"verify ran during a night run ({state})")
            self.assertEqual(self.alerts_sent(), "")

    def test_quiet_when_every_check_passes(self):
        self.night("inactive")
        self.pending.touch()
        self.verify('echo "ok    [day] x" >"$log"; echo "passed: 80   failed: 0" >>"$log"')
        r = self.run_it()
        self.assertEqual(r.returncode, 0)
        self.assertIn("passed: 80   failed: 0", r.stdout)
        self.assertEqual(self.alerts_sent(), "")
        self.assertFalse(self.pending.exists(), "the pending mark stayed after a run")
        self.assertTrue((self.logs / "latest.log").exists())

    def test_alerts_on_a_failed_check_and_still_exits_0(self):
        self.night("inactive")
        self.verify(
            'echo "FAIL  [day] settings read x" >"$log"; echo "passed: 79   failed: 1" >>"$log"; exit 1'
        )
        r = self.run_it()
        self.assertEqual(r.returncode, 0)
        sent = self.alerts_sent()
        self.assertIn("OpenHands verify failed after a deploy", sent)
        self.assertIn("passed: 79   failed: 1", sent)
        self.assertIn("FAIL  [day] settings read x", sent)
        self.assertIn("latest.log", sent)

    def test_alerts_when_verify_cannot_run(self):
        self.night("inactive")
        self.verify("exit 2")
        r = self.run_it()
        self.assertEqual(r.returncode, 0)
        self.assertIn("exited 2 without a summary", self.alerts_sent())

    def test_alerts_on_exit_0_without_a_summary(self):
        self.night("inactive")
        self.verify('echo "half a log" >"$log"')
        self.run_it()
        self.assertIn("exited 0 without a summary", self.alerts_sent())

    def test_keeps_the_previous_log(self):
        self.night("inactive")
        self.logs.mkdir()
        (self.logs / "latest.log").write_text("old\n")
        self.verify('echo "passed: 80   failed: 0" >"$log"')
        self.run_it()
        self.assertEqual((self.logs / "previous.log").read_text(), "old\n")
        self.assertIn("passed: 80", (self.logs / "latest.log").read_text())


if __name__ == "__main__":
    unittest.main(verbosity=2)
