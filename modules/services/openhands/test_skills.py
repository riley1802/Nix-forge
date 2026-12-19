"""Checks the skills the two OpenHands copies load (run by the build, see
checks/openhands-overnight.nix; also: python3 -B test_skills.py).

The folder of skills each copy sees at ~/.agents/skills is built in
openhands.nix from agent-skills/skills, this module's own skills/ and, for the
day copy, day-pull-requests.md. riley-core.md is loaded as a plain file with no
triggers, which is how OpenHands makes a skill part of every conversation.
"""

import os
import re
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
MODULE_SKILLS = os.path.join(HERE, "skills")
AGENT_SKILLS = os.path.join(ROOT, "agent-skills")
# Riley's pick, Dec 19 2026: needs him at the computer, pushes, merges and SSH to
# the desktop, which neither copy can do.
LEFT_OUT = ("cassini-feature-add",)


def front_matter(text):
    match = re.match(r"---\n(.*?)\n---\n", text, re.S)
    if not match:
        return None
    pairs = {}
    for line in match.group(1).splitlines():
        key, _, value = line.partition(":")
        pairs[key.strip()] = value.strip().strip('"')
    return pairs


def read(path):
    with open(path, encoding="utf-8") as handle:
        return handle.read()


class ModuleSkills(unittest.TestCase):
    def skills(self):
        return sorted(
            name
            for name in os.listdir(MODULE_SKILLS)
            if os.path.isfile(os.path.join(MODULE_SKILLS, name, "SKILL.md"))
        )

    def test_the_planning_skill_exists(self):
        self.assertIn("planning", self.skills())

    def test_every_skill_has_a_name_that_matches_its_folder(self):
        for name in self.skills():
            meta = front_matter(read(os.path.join(MODULE_SKILLS, name, "SKILL.md")))
            self.assertIsNotNone(meta, f"{name}: no front matter")
            self.assertEqual(meta.get("name"), name)
            self.assertGreater(len(meta.get("description", "")), 30, f"{name}: description too short")

    def test_skills_are_short_enough_for_a_small_model(self):
        for name in self.skills():
            size = len(read(os.path.join(MODULE_SKILLS, name, "SKILL.md")).encode())
            self.assertLess(size, 4500, f"{name} is {size} bytes; cut it")

    def test_the_planning_skill_says_the_rules(self):
        text = read(os.path.join(MODULE_SKILLS, "planning", "SKILL.md"))
        for needle in (
            "PLAN.md",  # where the plan lives
            ".git/info/exclude",  # never committed
            "- [ ]",  # a checklist
            "- [x]",  # ticked off
            "Check:",  # every step has a check
        ):
            self.assertIn(needle, text)
        # Planning comes before doing: the first numbered step is not an action on the task.
        first_step = re.search(r"^1\. (.*)$", text, re.M).group(1).lower()
        self.assertIn("read", first_step)

    def test_the_planning_skill_asks_for_a_plan_before_any_change(self):
        text = read(os.path.join(MODULE_SKILLS, "planning", "SKILL.md")).lower()
        self.assertIn("before you change", text)


class RileyCore(unittest.TestCase):
    def test_it_has_no_triggers_and_no_front_matter(self):
        # A file with triggers loads only when a keyword appears; with none it loads always.
        text = read(os.path.join(AGENT_SKILLS, "riley-core.md"))
        self.assertIsNone(front_matter(text))
        self.assertNotIn("triggers", text.split("\n", 1)[0])


class AgentSkills(unittest.TestCase):
    def test_all_fourteen_are_there(self):
        # cassini-feature-add is in agent-skills too, but no copy gets it (LEFT_OUT).
        folders = [
            name
            for name in os.listdir(os.path.join(AGENT_SKILLS, "skills"))
            if os.path.isfile(os.path.join(AGENT_SKILLS, "skills", name, "SKILL.md"))
            and name not in LEFT_OUT
        ]
        self.assertEqual(len(folders), 14)


class Assembled(unittest.TestCase):
    """make-skills.sh builds the folder each copy sees at ~/.agents/skills."""

    @classmethod
    def build(cls, copy):
        cls.tmp = getattr(cls, "tmp", tempfile.TemporaryDirectory())
        dest = os.path.join(cls.tmp.name, copy)
        subprocess.run(
            ["bash", os.path.join(HERE, "make-skills.sh"),
             os.path.join(AGENT_SKILLS), MODULE_SKILLS, os.path.join(HERE, "day-pull-requests.md"),
             os.path.join(HERE, "notes"), dest, copy],
            check=True,
        )
        return dest

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def folders(self, dest):
        return sorted(n for n in os.listdir(dest) if os.path.isfile(os.path.join(dest, n, "SKILL.md")))

    def test_both_copies_get_the_fourteen_skills_and_the_planning_skill(self):
        for copy in ("day", "night"):
            got = self.folders(self.build(copy))
            self.assertEqual(len(got), 15, got)
            for name in ("planning", "overnight-agent", "working-with-riley"):
                self.assertIn(name, got)
            for name in LEFT_OUT:
                self.assertNotIn(name, got)

    def test_riley_core_is_a_plain_file_in_both(self):
        for copy in ("day", "night"):
            path = os.path.join(self.build(copy), "riley-core.md")
            self.assertTrue(os.path.isfile(path))
            self.assertIsNone(front_matter(read(path)))

    def test_only_the_day_copy_has_the_pull_request_instructions(self):
        self.assertTrue(os.path.isfile(os.path.join(self.build("day"), "pull-requests.md")))
        self.assertFalse(os.path.exists(os.path.join(self.build("night"), "pull-requests.md")))

    def test_a_copy_name_that_is_not_day_or_night_is_refused(self):
        done = subprocess.run(
            ["bash", os.path.join(HERE, "make-skills.sh"), AGENT_SKILLS, MODULE_SKILLS,
             os.path.join(HERE, "day-pull-requests.md"), os.path.join(HERE, "notes"),
             os.path.join(tempfile.gettempdir(), "never-made"), "week"],
            capture_output=True, text=True,
        )
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("day or night", done.stderr)


class Notes(unittest.TestCase):
    """Each copy gets a short note, always loaded, on what it cannot do from its
    container (the walls: verify-boundaries.sh proves them)."""

    def note(self, copy):
        return read(os.path.join(HERE, "notes", f"{copy}.md"))

    def test_each_copy_has_a_plain_short_note(self):
        for copy in ("day", "night"):
            text = self.note(copy)
            self.assertIsNone(front_matter(text), copy)
            self.assertLess(len(text.encode()), 3000, f"{copy} note is too long for a small model")

    def test_both_notes_name_the_doors_and_the_walls(self):
        for copy in ("day", "night"):
            text = self.note(copy)
            for needle in ("/projects", "/knowledge-base", "/repos", "8888", "11235", "sudo", "Pi"):
                self.assertIn(needle, text, f"{copy}: {needle}")

    def test_the_day_note_says_it_reads_github_and_asks_for_pull_requests(self):
        text = self.note("day")
        self.assertIn("read-only", text)
        self.assertIn("pull-requests", text)

    def test_the_night_note_says_it_has_no_github_at_all(self):
        self.assertIn("no GitHub", self.note("night"))

    def test_the_assembled_folder_has_the_note_as_this_container(self):
        for copy in ("day", "night"):
            dest = Assembled.build(copy)
            self.assertEqual(read(os.path.join(dest, "this-container.md")), self.note(copy))


if __name__ == "__main__":
    sys.exit(0 if unittest.main(verbosity=2, exit=False).result.wasSuccessful() else 1)
