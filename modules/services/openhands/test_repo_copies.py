"""Stand-in check for repo-copies.sh: local bare repos play GitHub."""

import os
import pathlib
import subprocess
import tempfile
import unittest

HERE = pathlib.Path(__file__).resolve().parent
SCRIPT = HERE / "repo-copies.sh"
GIT_ENV = {
    "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@t",
    "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_SYSTEM": "/dev/null",
}


def git(*args, cwd=None):
    env = {**os.environ, **GIT_ENV}
    return subprocess.run(["git", *args], cwd=cwd, env=env, check=True, capture_output=True, text=True).stdout


class RepoCopies(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = pathlib.Path(tmp.name)
        self.github = self.root / "github"
        self.out = self.root / "repos"
        self.work = self.root / "work"
        self.work.mkdir()
        # Nix-forge's default branch is staging, Cassini's is main.
        for name, branch in (("Nix-forge", "staging"), ("Cassini", "main")):
            self.publish(name, branch, {"README.md": f"{name} 1\n"}, first=True)

    def publish(self, name, branch, files, first=False, force=False):
        bare = self.github / "riley1802" / f"{name}.git"
        clone = self.work / name
        if first:
            bare.parent.mkdir(parents=True, exist_ok=True)
            git("init", "-q", "--bare", "-b", branch, str(bare))
            git("clone", "-q", str(bare), str(clone))
            git("checkout", "-q", "-b", branch, cwd=clone)
        for path, text in files.items():
            (clone / path).parent.mkdir(parents=True, exist_ok=True)
            (clone / path).write_text(text)
        git("add", "-A", cwd=clone)
        git("commit", "-q", "-m", "change", *(["--amend"] if force else []), cwd=clone)
        git("push", "-q", *(["--force"] if force else []), "origin", branch, cwd=clone)

    def run_script(self, **extra):
        env = {
            **os.environ, **GIT_ENV,
            "REPOS_DIR": str(self.out), "GITHUB_GIT_BASE": f"file://{self.github}",
            "REPO_LIST": "riley1802/Nix-forge riley1802/Cassini", "GH_TOKEN": "SECRET-TOKEN-VALUE",
            **extra,
        }
        return subprocess.run(["bash", str(SCRIPT)], env=env, capture_output=True, text=True, timeout=120)

    def test_the_first_run_clones_both_on_their_default_branches(self):
        done = self.run_script()
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual((self.out / "Nix-forge" / "README.md").read_text(), "Nix-forge 1\n")
        self.assertEqual(git("branch", "--show-current", cwd=self.out / "Nix-forge").strip(), "staging")
        self.assertEqual(git("branch", "--show-current", cwd=self.out / "Cassini").strip(), "main")

    def test_the_next_run_brings_in_new_commits(self):
        self.run_script()
        self.publish("Nix-forge", "staging", {"docs/new.md": "new\n"})
        self.assertEqual(self.run_script().returncode, 0)
        self.assertEqual((self.out / "Nix-forge" / "docs" / "new.md").read_text(), "new\n")

    def test_a_rewritten_history_and_local_edits_are_both_put_right(self):
        self.run_script()
        (self.out / "Cassini" / "README.md").write_text("scribbled\n")
        (self.out / "Cassini" / "stray.txt").write_text("stray\n")
        self.publish("Cassini", "main", {"README.md": "Cassini rewritten\n"}, force=True)
        self.assertEqual(self.run_script().returncode, 0)
        self.assertEqual((self.out / "Cassini" / "README.md").read_text(), "Cassini rewritten\n")
        self.assertFalse((self.out / "Cassini" / "stray.txt").exists())

    def test_one_repo_failing_does_not_stop_the_other_and_keeps_the_old_copy(self):
        self.run_script()
        (self.github / "riley1802" / "Cassini.git").rename(self.github / "riley1802" / "Gone.git")
        self.publish("Nix-forge", "staging", {"later.md": "later\n"})
        done = self.run_script()
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("Cassini", done.stderr)
        self.assertTrue((self.out / "Nix-forge" / "later.md").exists())
        self.assertTrue((self.out / "Cassini" / "README.md").exists())

    def test_the_token_is_never_written_down(self):
        self.run_script()
        for path in self.out.rglob("*"):
            if path.is_file():
                self.assertNotIn(b"SECRET-TOKEN-VALUE", path.read_bytes(), str(path))

    def test_the_copies_can_be_read_by_anyone(self):
        self.run_script()
        for path in (self.out, self.out / "Nix-forge", self.out / "Nix-forge" / "README.md"):
            self.assertTrue(path.stat().st_mode & 0o004, str(path))


if __name__ == "__main__":
    unittest.main()
