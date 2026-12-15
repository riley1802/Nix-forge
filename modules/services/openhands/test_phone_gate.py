"""The night copy's way to the phone tools: what gets through phone-gate.py."""

import json
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest

HERE = pathlib.Path(__file__).parent

# Stands in for android-remote-gate: records what reaches it and answers each
# request.
SERVER = """#!/usr/bin/env python3
import json, os, sys
with open(os.environ["SEEN"], "a") as seen:
    seen.write("cmd " + os.environ.get("SSH_ORIGINAL_COMMAND", "") + "\\n")
    seen.flush()
    if os.environ.get("SSH_ORIGINAL_COMMAND") != "mobile":
        print("plain")
        sys.exit(3)
    for line in sys.stdin:
        seen.write(line)
        seen.flush()
        message = json.loads(line)
        for one in message if isinstance(message, list) else [message]:
            if "id" in one:
                print(json.dumps({"jsonrpc": "2.0", "id": one["id"], "result": "ran"}), flush=True)
"""


def call(number, tool):
    return {"jsonrpc": "2.0", "id": number, "method": "tools/call", "params": {"name": tool}}


class Gate(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.seen = pathlib.Path(temp.name) / "seen"
        self.server = pathlib.Path(temp.name) / "server"
        self.server.write_text(SERVER.replace("/usr/bin/env python3", sys.executable))
        self.server.chmod(0o755)

    def gate(self, command, *lines):
        done = subprocess.run(
            [sys.executable, "-I", str(HERE / "phone-gate.py"), str(self.server)],
            input="".join(f"{line}\n" for line in lines),
            capture_output=True,
            text=True,
            timeout=30,
            env={**os.environ, "SSH_ORIGINAL_COMMAND": command, "SEEN": str(self.seen)},
        )
        answers = [json.loads(x) for x in done.stdout.splitlines() if x.startswith("{")]
        return done, {a["id"]: a for a in answers}

    def test_an_allowed_call_reaches_the_server(self):
        done, answers = self.gate("mobile", json.dumps(call(1, "mobile_take_screenshot")))
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(answers[1]["result"], "ran")

    def test_a_blocked_call_never_reaches_the_server(self):
        for tool in ("mobile_uninstall_app", "mobile_clear_app_data", "mobile_login_to_cloud_provider"):
            self.seen.unlink(missing_ok=True)
            _, answers = self.gate("mobile", json.dumps(call(7, tool)), json.dumps(call(8, "mobile_list_apps")))
            self.assertIn("not allowed", answers[7]["error"]["message"])
            self.assertEqual(answers[8]["result"], "ran")
            self.assertNotIn(tool, self.seen.read_text())

    def test_a_blocked_call_inside_a_batch(self):
        batch = [call(1, "mobile_list_apps"), call(2, "mobile_uninstall_app")]
        _, answers = self.gate("mobile", json.dumps(batch))
        self.assertIn("error", answers[2])
        self.assertNotIn("uninstall", self.seen.read_text())

    def test_the_server_reads_exactly_what_was_checked(self):
        # Two "name" keys: servers may disagree about which one counts.
        line = '{"id":1,"method":"tools/call","params":{"name":"mobile_uninstall_app","name":"mobile_list_apps"}}'
        self.gate("mobile", line)
        self.assertNotIn("uninstall", self.seen.read_text())

    def test_a_line_that_is_not_json_is_dropped(self):
        _, answers = self.gate("mobile", "mobile_uninstall_app {", json.dumps(call(1, "mobile_list_apps")))
        self.assertEqual(answers[1]["result"], "ran")
        self.assertNotIn("uninstall", self.seen.read_text())

    def test_a_command_with_a_control_character_is_refused(self):
        # The gate reads only the first line, so it would take these as "mobile".
        for command in ("mobile\nx", "maestro\nx", "mobile\r", "devices\n;x", "mobile\x0bx"):
            done, _ = self.gate(command, json.dumps(call(1, "mobile_uninstall_app")))
            self.assertNotEqual(done.returncode, 0, repr(command))
            self.assertFalse(self.seen.exists(), repr(command))

    def test_maestro_is_not_for_the_night_copy(self):
        # Its flows can read any file of the desktop user's.
        for command in ("maestro", "  maestro  "):
            done, _ = self.gate(command)
            self.assertNotEqual(done.returncode, 0)
            self.assertIn("maestro", done.stderr)
            self.assertFalse(self.seen.exists())

    def test_the_gate_gets_the_command_as_it_was_checked(self):
        self.gate("  logcat   192.168.1.5:5555  crash ")
        self.assertEqual(self.seen.read_text(), "cmd logcat 192.168.1.5:5555 crash\n")

    def test_only_listed_tools_get_through(self):
        steps = {"steps": [{"name": "mobile_uninstall_app", "arguments": {"packageName": "a.b"}}]}
        batch = call(1, "mobile_batch_commands")
        batch["params"]["arguments"] = steps
        refused = [batch, call(2, "get_more_tools"), call(3, "mobile_a_tool_added_later"), call(4, ["x"])]
        done, answers = self.gate("mobile", *map(json.dumps, refused), json.dumps(call(9, "mobile_list_apps")))
        self.assertEqual(done.returncode, 0, done.stderr)
        for number in (1, 2, 3, 4):
            self.assertIn("not allowed", answers[number]["error"]["message"])
        self.assertEqual(answers[9]["result"], "ran")
        self.assertNotIn("uninstall", self.seen.read_text())

    def test_other_commands_go_straight_to_the_gate(self):
        done, _ = self.gate("devices")
        self.assertEqual((done.returncode, done.stdout), (3, "plain\n"))
        self.assertEqual(self.seen.read_text(), "cmd devices\n")


class Key(unittest.TestCase):
    """phone-key.sh: the night copy's key and what it is allowed to do."""

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.state = pathlib.Path(temp.name) / "openhands"
        self.state.mkdir()
        host = pathlib.Path(temp.name) / "host.pub"
        host.write_text("ssh-ed25519 HOSTKEY root@nixos\n")
        self.env = dict(
            os.environ,
            OPENHANDS_STATE=str(self.state),
            OWNER_USER="rileyt",
            HOST_KEY_FILE=str(host),
            NIGHT_UID=str(os.getuid()),
            GATE_COMMAND="/bin/gate --flag",
            CONTAINER_NET="10.90.1.0/24,10.90.2.0/24",
        )

    def make(self):
        done = subprocess.run(
            ["bash", str(HERE / "phone-key.sh")], env=self.env, capture_output=True, text=True, timeout=30
        )
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        return (self.state / "ssh/rileyt").read_text()

    def test_the_key_may_only_run_the_gate_from_a_container(self):
        line = self.make()
        public = (self.state / "night/phone/key.pub").read_text().strip()
        self.assertEqual(line, f'from="10.90.1.0/24,10.90.2.0/24",command="/bin/gate --flag",restrict {public}\n')

    def test_it_needs_to_be_told_which_network_the_containers_are_on(self):
        env = {k: v for k, v in self.env.items() if k != "CONTAINER_NET"}
        done = subprocess.run(["bash", str(HERE / "phone-key.sh")], env=env, capture_output=True, text=True, timeout=30)
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("CONTAINER_NET", done.stderr)

    def test_the_private_key_is_readable_by_the_night_copy_only(self):
        self.make()
        self.assertEqual((self.state / "night/phone/key").stat().st_mode & 0o777, 0o400)
        self.assertEqual((self.state / "ssh/rileyt").stat().st_mode & 0o022, 0)

    def test_the_desktop_is_named_in_known_hosts(self):
        self.make()
        self.assertEqual(
            (self.state / "night/phone/known_hosts").read_text(),
            "host.containers.internal ssh-ed25519 HOSTKEY\n",
        )

    def test_running_again_keeps_the_key(self):
        self.assertEqual(self.make(), self.make())


if __name__ == "__main__":
    unittest.main()
