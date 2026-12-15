"""verify-boundaries.sh against configure.py, without containers.

- The day copy's phone tools server: the check reads its name from
  configure.py (PHONE_SERVER), so a rename there cannot leave it behind (it
  looked for "mobile" after configure.py had moved to "nixforge-phone").
- The settings check passes for the settings configure.py saves, and fails
  when the server is missing or switched off.
- nft: found on PATH, or else as openhands-wall.service runs it (under pkexec
  the PATH is the user's, which has no nft).

Run from a folder holding configure.py and verify-boundaries.sh:
    python3 -B test_verify_boundaries.py
"""

import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = pathlib.Path(__file__).resolve().parent
SCRIPT = (HERE / "verify-boundaries.sh").read_text()
sys.path.insert(0, str(HERE))
import configure  # noqa: E402


def header():
    """The script's lines from script_dir= to the end of nft_bin=, as bash."""
    lines = SCRIPT.splitlines()
    start = next(i for i, l in enumerate(lines) if l.startswith("script_dir="))
    end = next(i for i, l in enumerate(lines) if l.startswith("nft_bin="))
    while not lines[end].rstrip().endswith(')"'):
        end += 1
    return "\n".join(lines[start : end + 1])


def run_header(path):
    """Runs the header next to a copy of configure.py; returns (phone_server, nft_bin)."""
    with tempfile.TemporaryDirectory() as tmp:
        shutil.copy(HERE / "configure.py", tmp)
        probe = pathlib.Path(tmp, "probe.sh")
        probe.write_text(header() + '\nprintf "%s|%s" "$phone_server" "$nft_bin"\n')
        out = subprocess.run(
            [shutil.which("bash"), str(probe)],
            env={"PATH": path},
            capture_output=True,
            text=True,
            check=True,
        ).stdout
    return tuple(out.split("|", 1))


def stub(folder, name, body):
    p = pathlib.Path(folder, name)
    p.write_text(f"#!{shutil.which('bash')}\n{body}\n")
    p.chmod(0o755)


def settings_check(settings, phone_server):
    """The settings check's Python, run on a settings dict like the API's."""
    m = re.search(r"^(c=d\['conversation_settings'\]\n.*?^print\(.*?\))\\\"", SCRIPT, re.M | re.S)
    assert m, "the settings check's Python was not found in verify-boundaries.sh"
    code = m.group(1).replace("$phone_server", phone_server)
    printed = []
    exec(code, {"d": settings, "print": lambda *a: printed.append(" ".join(map(str, a)))})
    return printed[0]


def saved(mcp):
    return {
        "conversation_settings": {"confirmation_mode": False, "security_analyzer": "none"},
        "agent_settings": {"mcp_config": mcp},
    }


class PhoneServerName(unittest.TestCase):
    def test_read_from_configure(self):
        base = os.pathsep.join(os.path.dirname(shutil.which(c)) for c in ("sed", "grep", "head"))
        self.assertEqual(run_header(base)[0], configure.PHONE_SERVER)

    def test_no_name_written_into_the_check(self):
        self.assertNotIn("'mobile' in", SCRIPT)
        self.assertIn("get('$phone_server')", SCRIPT)


class SettingsCheck(unittest.TestCase):
    name = configure.PHONE_SERVER
    entry = {"transport": "stdio", "command": "ssh", "args": ["phone-host", "mobile"]}

    def test_passes_as_configure_saves_it(self):
        self.assertEqual(settings_check(saved({self.name: self.entry}), self.name), "False none True")

    def test_passes_when_the_server_marks_it_enabled(self):
        got = settings_check(saved({self.name: {**self.entry, "enabled": True}}), self.name)
        self.assertEqual(got, "False none True")

    def test_fails_when_switched_off(self):
        got = settings_check(saved({self.name: {**self.entry, "enabled": False}}), self.name)
        self.assertEqual(got, "False none False")

    def test_fails_when_missing_or_renamed(self):
        self.assertEqual(settings_check(saved({"mobile": self.entry}), self.name), "False none False")
        self.assertEqual(settings_check(saved(None), self.name), "False none False")


class Nft(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.tmp)
        self.tools = os.pathsep.join(os.path.dirname(shutil.which(c)) for c in ("sed", "grep", "head"))

    def test_from_the_wall_unit_when_not_on_path(self):
        unit = "/nix/store/abc123-nftables-1.1.3/bin/nft"
        stub(
            self.tmp,
            "systemctl",
            f'echo "{{ path={unit} ; argv[]={unit} -f /nix/store/x-wall.nft ; ignore_errors=no ; }}"',
        )
        self.assertEqual(run_header(self.tmp + os.pathsep + self.tools)[1], unit)

    def test_from_path_first(self):
        stub(self.tmp, "nft", "exit 0")
        stub(self.tmp, "systemctl", "echo '{ path=/nix/store/other/bin/nft ; }'")
        self.assertEqual(run_header(self.tmp + os.pathsep + self.tools)[1], os.path.join(self.tmp, "nft"))


if __name__ == "__main__":
    unittest.main(verbosity=2)
