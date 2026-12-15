"""Stand-in check for network-ensure.sh: a fake `podman` keeps the networks and
the containers on them in a JSON file."""

import json
import os
import pathlib
import stat
import subprocess
import sys
import tempfile
import unittest

HERE = pathlib.Path(__file__).resolve().parent
SCRIPT = HERE / "network-ensure.sh"

FAKE_PODMAN = r'''#!PYTHON
import json, sys
path = sys.argv[0].rsplit("/", 1)[0] + "/state.json"
state = json.load(open(path))
args = sys.argv[1:]
def save():
    json.dump(state, open(path, "w"))
state["calls"].append(" ".join(args))
if args[:2] == ["network", "exists"]:
    save(); sys.exit(0 if args[2] in state["networks"] else 1)
if args[:2] == ["network", "inspect"]:
    n = state["networks"][args[2]]
    print(json.dumps([{"name": args[2], "network_interface": n["iface"],
                       "subnets": [{"subnet": n["subnet"], "gateway": n["gateway"]}]}]))
    save(); sys.exit(0)
if args[:2] == ["network", "create"]:
    opts = {}
    it = iter(args[2:-1])
    for k in it:
        opts[k] = next(it)
    state["networks"][args[-1]] = {"subnet": opts["--subnet"], "gateway": opts["--gateway"], "iface": opts["--interface-name"]}
    save(); sys.exit(0)
if args[:2] == ["network", "rm"]:
    if state["attached"].get(args[2]):
        save(); print("Error: network in use", file=sys.stderr); sys.exit(2)
    del state["networks"][args[2]]
    save(); sys.exit(0)
if args[0] == "ps":
    name = [a for a in args if a.startswith("network=")][0].split("=", 1)[1]
    print("\n".join(state["attached"].get(name, [])))
    save(); sys.exit(0)
print("fake podman: unexpected", args, file=sys.stderr); sys.exit(99)
'''


class Networks(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.bin = pathlib.Path(tmp.name)
        podman = self.bin / "podman"
        podman.write_text(FAKE_PODMAN.replace("#!PYTHON", f"#!{sys.executable}", 1))  # no /usr/bin/env in the Nix sandbox
        podman.chmod(podman.stat().st_mode | stat.S_IXUSR)
        self.state = {"networks": {}, "attached": {}, "calls": []}

    def run_script(self, *args):
        (self.bin / "state.json").write_text(json.dumps(self.state))
        env = {**os.environ, "PATH": f"{self.bin}:{os.environ['PATH']}"}
        done = subprocess.run(["bash", str(SCRIPT), *args], env=env, capture_output=True, text=True, timeout=30)
        self.state = json.loads((self.bin / "state.json").read_text())
        return done

    def mutating(self):
        return [c for c in self.state["calls"] if c.startswith(("network create", "network rm"))]

    NEW = ("openhands-day", "10.90.1.0/24", "10.90.1.1", "podman-ohd")

    def test_a_missing_network_is_created(self):
        done = self.run_script(*self.NEW)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(self.state["networks"]["openhands-day"],
                         {"subnet": "10.90.1.0/24", "gateway": "10.90.1.1", "iface": "podman-ohd"})

    def test_a_network_that_matches_is_left_alone(self):
        self.state["networks"]["openhands-day"] = {"subnet": "10.90.1.0/24", "gateway": "10.90.1.1", "iface": "podman-ohd"}
        self.state["attached"]["openhands-day"] = ["openhands-day"]
        done = self.run_script(*self.NEW)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(self.mutating(), [])

    def test_a_different_subnet_is_removed_and_made_again(self):
        self.state["networks"]["openhands-day"] = {"subnet": "10.90.7.0/24", "gateway": "10.90.7.1", "iface": "podman-ohd"}
        done = self.run_script(*self.NEW)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(self.state["networks"]["openhands-day"]["subnet"], "10.90.1.0/24")
        self.assertEqual(self.mutating()[0], "network rm openhands-day")

    def test_a_different_bridge_name_is_made_again_too(self):
        self.state["networks"]["openhands-day"] = {"subnet": "10.90.1.0/24", "gateway": "10.90.1.1", "iface": "podman9"}
        self.assertEqual(self.run_script(*self.NEW).returncode, 0)
        self.assertEqual(self.state["networks"]["openhands-day"]["iface"], "podman-ohd")

    def test_a_wrong_network_with_a_container_on_it_is_never_pulled_from_under_it(self):
        self.state["networks"]["openhands-day"] = {"subnet": "10.90.7.0/24", "gateway": "10.90.7.1", "iface": "podman-ohd"}
        self.state["attached"]["openhands-day"] = ["openhands-day"]
        done = self.run_script(*self.NEW)
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("openhands-day", done.stderr)
        self.assertEqual(self.mutating(), [])
        self.assertEqual(self.state["networks"]["openhands-day"]["subnet"], "10.90.7.0/24")

    def test_the_old_shared_network_is_removed_when_nothing_is_on_it(self):
        self.state["networks"]["openhands"] = {"subnet": "10.90.0.0/24", "gateway": "10.90.0.1", "iface": "podman-oh"}
        done = self.run_script(*self.NEW, "openhands")
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertNotIn("openhands", self.state["networks"])
        self.assertIn("openhands-day", self.state["networks"])

    def test_the_old_shared_network_with_the_night_still_on_it_is_left_for_later(self):
        # Tonight's switch: the day copy restarts at the deploy, the night copy keeps
        # running on the old network until its next start. Its network is not pulled away.
        self.state["networks"]["openhands"] = {"subnet": "10.90.0.0/24", "gateway": "10.90.0.1", "iface": "podman-oh"}
        self.state["attached"]["openhands"] = ["openhands-night"]
        done = self.run_script(*self.NEW, "openhands")
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn("openhands", self.state["networks"])
        self.assertIn("openhands-day", self.state["networks"])
        self.assertIn("openhands-night", done.stderr + done.stdout)

    def test_it_is_idempotent_and_the_second_run_cleans_up_after_the_night_moved(self):
        self.state["networks"]["openhands"] = {"subnet": "10.90.0.0/24", "gateway": "10.90.0.1", "iface": "podman-oh"}
        self.state["attached"]["openhands"] = ["openhands-night"]
        self.run_script(*self.NEW, "openhands")
        self.state["attached"]["openhands"] = []
        self.assertEqual(self.run_script(*self.NEW, "openhands").returncode, 0)
        self.assertNotIn("openhands", self.state["networks"])

    def test_missing_arguments_are_refused(self):
        self.assertNotEqual(self.run_script("openhands-day").returncode, 0)


if __name__ == "__main__":
    unittest.main()
