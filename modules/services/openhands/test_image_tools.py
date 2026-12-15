"""Checks image/tools.list, the one list of tools baked into both OpenHands
images (run by the build, see checks/openhands-overnight.nix; also:
python3 -B test_image_tools.py).

A line is:  <kind> <name> => <command that proves it runs>
  apt     <name>  a Debian package, installed with apt-get
  recipe  <name>  a script image/recipes/<name>.sh, run as root during the build
  base    <name>  already in the base image; only the check runs
"""

import os
import re
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
LIST = os.path.join(HERE, "image", "tools.list")
RECIPES = os.path.join(HERE, "image", "recipes")

LINE = re.compile(r"^(apt|recipe|base)\s+([a-z0-9][a-z0-9+._-]*)\s+=>\s+(\S.*)$")

# Riley's list (plan of Dec 14 2026): every one of these must be in the file.
REQUIRED = {
    "unzip", "zip", "7zip", "uv", "rust", "ripgrep", "fd-find", "jq",
    "openjdk-21-jdk-headless", "gradle", "android-sdk",
}


def entries():
    found = []
    with open(LIST, encoding="utf-8") as handle:
        for number, raw in enumerate(handle, 1):
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            match = LINE.match(line)
            if not match:
                raise AssertionError(f"tools.list line {number} is not '<apt|recipe|base> <name> => <check>': {line!r}")
            found.append(match.groups())
    return found


class ToolsList(unittest.TestCase):
    def test_every_line_has_the_right_shape(self):
        self.assertGreater(len(entries()), 0)

    def test_it_says_how_to_add_a_tool(self):
        with open(LIST, encoding="utf-8") as handle:
            head = "".join(line for line in handle if line.startswith("#")).lower()
        self.assertIn("to add a tool", head)

    def test_no_name_twice(self):
        names = [name for _, name, _ in entries()]
        self.assertEqual(sorted(names), sorted(set(names)))

    def test_riley_s_tools_are_all_there(self):
        names = {name for _, name, _ in entries()}
        self.assertEqual(REQUIRED - names, set())

    def test_each_recipe_line_has_its_script_and_each_script_a_line(self):
        wanted = {name for kind, name, _ in entries() if kind == "recipe"}
        have = {f[:-3] for f in os.listdir(RECIPES) if f.endswith(".sh")}
        self.assertEqual(wanted, have)

    def test_apt_and_base_lines_have_no_script(self):
        for kind, name, _ in entries():
            if kind != "recipe":
                self.assertFalse(os.path.exists(os.path.join(RECIPES, name + ".sh")), name)

    def test_recipes_stop_on_error_and_check_what_they_download(self):
        for name in os.listdir(RECIPES):
            with open(os.path.join(RECIPES, name), encoding="utf-8") as handle:
                text = handle.read()
            self.assertIn("set -euo pipefail", text, name)
            self.assertIn("sha256sum", text, f"{name} downloads without checking a hash")


class InstallScript(unittest.TestCase):
    """install-tools.sh is what the image build runs; --plan shows what it would do."""

    def plan(self, text):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "tools.list")
            with open(path, "w", encoding="utf-8") as handle:
                handle.write(text)
            out = subprocess.run(
                ["bash", os.path.join(HERE, "image", "install-tools.sh"), "--plan", path],
                check=True, capture_output=True, text=True,
            ).stdout
        return dict(line.split(": ", 1) for line in out.splitlines())

    def test_apt_packages_come_first_then_recipes_and_base_is_skipped(self):
        got = self.plan(
            "# note\n"
            "recipe  rust   => rustc --version\n"
            "apt     unzip  => unzip -v\n"
            "base    jq     => jq --version\n"
            "apt     zip    => zip -v\n"
        )
        self.assertEqual(got, {"apt": "unzip zip", "recipe": "rust"})

    def test_a_bad_line_stops_the_build(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "tools.list")
            with open(path, "w", encoding="utf-8") as handle:
                handle.write("apt unzip\n")
            done = subprocess.run(
                ["bash", os.path.join(HERE, "image", "install-tools.sh"), "--plan", path],
                capture_output=True, text=True,
            )
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("not '<apt|recipe|base>", done.stderr)

    def test_the_real_list_plans_cleanly(self):
        got = subprocess.run(
            ["bash", os.path.join(HERE, "image", "install-tools.sh"), "--plan", LIST],
            check=True, capture_output=True, text=True,
        ).stdout
        self.assertIn("openjdk-21-jdk-headless", got)
        self.assertIn("recipe: rust gradle android-sdk", got)


class Context(unittest.TestCase):
    """make-context.sh writes the folder the image is built from. One layer per
    recipe, so a failed or changed recipe does not redo the others' downloads."""

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        phone = os.path.join(cls.tmp.name, "phone-tools.sh")
        with open(phone, "w", encoding="utf-8") as handle:
            handle.write("#!/bin/sh\necho phone\n")
        cls.dest = os.path.join(cls.tmp.name, "ctx")
        subprocess.run(
            ["bash", os.path.join(HERE, "image", "make-context.sh"),
             os.path.join(HERE, "image"), phone, cls.dest, "someuser"],
            check=True,
        )
        with open(os.path.join(cls.dest, "Containerfile"), encoding="utf-8") as handle:
            cls.containerfile = handle.read()

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def test_the_marker_is_replaced_and_the_base_is_an_argument(self):
        self.assertNotIn("#TOOLS#", self.containerfile)
        self.assertIn("FROM ${BASE}", self.containerfile)

    def test_apt_comes_first_then_one_layer_per_recipe_in_list_order(self):
        text = self.containerfile
        apt = text.index("install-tools.sh --apt")
        order = [text.index(f"RUN bash /opt/image/recipes/{n}.sh") for n in ("rust", "gradle", "android-sdk")]
        self.assertLess(apt, min(order))
        self.assertEqual(order, sorted(order))
        self.assertIn("openjdk-21-jdk-headless", text[apt:order[0]])
        # A recipe's file is copied just before it runs, so editing one leaves earlier layers cached.
        self.assertLess(text.index("COPY recipes/android-sdk.sh"), order[2])
        self.assertGreater(text.index("COPY recipes/android-sdk.sh"), order[1])

    def test_the_list_itself_is_not_in_the_image_layers(self):
        # Changing a check command must not rebuild anything.
        copies = [line for line in self.containerfile.splitlines() if line.startswith("COPY")]
        self.assertEqual([line for line in copies if "tools.list" in line], [])

    def test_plan_md_is_ignored_by_git_for_every_repo_in_the_container(self):
        with open(os.path.join(self.dest, "gitignore"), encoding="utf-8") as handle:
            self.assertIn("PLAN.md", handle.read().split())
        self.assertIn("git config --system core.excludesFile /etc/openhands-gitignore", self.containerfile)

    def test_the_phone_pieces_are_there(self):
        with open(os.path.join(self.dest, "ssh_config"), encoding="utf-8") as handle:
            self.assertIn("User someuser", handle.read())
        self.assertTrue(os.path.exists(os.path.join(self.dest, "phone-tools")))


if __name__ == "__main__":
    sys.exit(0 if unittest.main(verbosity=2, exit=False).result.wasSuccessful() else 1)
