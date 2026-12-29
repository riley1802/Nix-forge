"""Offline tests: a made-up process list and a stand-in for ssh."""
import pathlib
import subprocess
import sys
import tempfile
import time
import unittest

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import rust_server_watch as w  # noqa: E402

REAPER = ["/home/x/Steam/steamrt64/reaper", "SteamLaunch"]


class Processes(unittest.TestCase):
    def look(self, *procs):
        with tempfile.TemporaryDirectory() as d:
            pathlib.Path(d, "self").mkdir()
            pathlib.Path(d, "99").mkdir()  # ended between the listing and the look
            for pid, (comm, args) in enumerate(procs, 100):
                p = pathlib.Path(d, str(pid))
                p.mkdir()
                (p / "comm").write_text(comm + "\n")
                (p / "cmdline").write_bytes(b"".join(a.encode() + b"\0" for a in args))
            return w.is_open(proc=d)

    def test_steam_launch_counts_before_the_game_is_up(self):
        self.assertTrue(self.look(("reaper", REAPER + ["AppId=252490", "--", "bash"])))

    def test_the_game_itself_counts(self):
        self.assertTrue(self.look(("RustClient.exe", ["Z:\\Rust\\RustClient.exe"])))

    def test_other_things_do_not(self):
        self.assertFalse(self.look())
        self.assertFalse(self.look(("reaper", REAPER + ["AppId=655500", "--", "bash"])))
        self.assertFalse(self.look(("reaper", REAPER + ["AppId=2524901", "--", "bash"])))
        # Text about Rust in another program's command line, like a shell's.
        self.assertFalse(self.look(("sh", ["sh", "-c", "reaper SteamLaunch AppId=252490 RustClient.exe"])))
        self.assertFalse(self.look(("RustClient.exe", [])))  # dead, not cleared yet


class SshLine(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = pathlib.Path(tmp.name)
        self.out = self.dir / "out"

    def lines(self):
        return self.out.read_text().count("open\n") if self.out.exists() else 0

    def test_lines_arrive_and_closing_ends_it(self):
        line = w.Line(["sh", "-c", f"cat >> {self.out}"])
        self.assertTrue(line.tell(0))
        self.assertTrue(line.tell(15))
        ssh = line.ssh
        line.drop()
        self.assertEqual(self.lines(), 2)
        self.assertEqual(ssh.returncode, 0)

    def test_a_dropped_connection_is_opened_again_after_a_pause(self):
        line = w.Line(["sh", "-c", f"head -n1 >> {self.out}"])
        line.tell(0)
        line.ssh.wait(5)
        self.assertFalse(line.tell(2))  # too soon
        self.assertTrue(line.tell(6))
        line.drop()
        self.assertEqual(self.lines(), 2)

    def test_whole_program_with_a_stand_in_game(self):
        ssh = self.dir / "ssh"
        ssh.write_text(f"#!/bin/sh\nexec cat >> {self.out}\n")
        ssh.chmod(0o755)
        # A process named reaper, with the arguments Steam gives its own.
        (self.dir / "reaper").symlink_to(pathlib.Path(sys.executable).resolve())
        (self.dir / "SteamLaunch").write_text("import time; time.sleep(60)\n")
        prog = subprocess.Popen(
            [sys.executable, "-B", str(HERE / "rust_server_watch.py"), "--app", "1", "--ssh", str(ssh)],
            stdout=subprocess.PIPE, text=True)
        self.addCleanup(prog.stdout.close)
        self.addCleanup(prog.wait, 10)
        self.addCleanup(prog.terminate)
        time.sleep(3)
        self.assertEqual(self.lines(), 0)
        game = subprocess.Popen([str(self.dir / "reaper"), "SteamLaunch", "AppId=1"], cwd=self.dir)
        try:
            end = time.time() + 10
            while not self.lines():
                self.assertLess(time.time(), end, "the desktop was never told")
                time.sleep(0.2)
        finally:
            game.kill()
            game.wait()
        self.assertIn("open", prog.stdout.readline())
        self.assertIn("closed", prog.stdout.readline())


if __name__ == "__main__":
    unittest.main()
