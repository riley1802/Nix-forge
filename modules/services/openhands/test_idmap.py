"""openhands.nix and idmap-probe.sh must write the idmapped-mount option the
way Podman reads it. From Podman's docs: each triplet is
<id on disk>-<host id>-<length>, and the host id is a raw host uid unless the
mapping starts with "@", which makes it an id inside the container's user
namespace. With --userns=auto the container's host range is not known ahead, so
only the "@" form can work. (A first version without it showed every file as
65534 and refused every write: idmap-probe, Dec 14 2026.)"""

import os
import re
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))


def read(name):
    with open(os.path.join(HERE, name), encoding="utf-8") as handle:
        return handle.read()


class Idmap(unittest.TestCase):
    def test_the_module_maps_disk_owner_to_the_container_user_with_an_at_sign(self):
        text = read("openhands.nix")
        line = re.search(r'"idmap=uids=([^"]*);gids=([^"]*)"', text)
        self.assertIsNotNone(line, "no idmap option in openhands.nix")
        for part in line.groups():
            self.assertTrue(part.startswith("@"), f"'{part}' needs a leading @ (relative to the container)")
        # <disk owner>-<container user>-1, in that order
        self.assertRegex(line.group(1), r"^@\$\{toString hostUid\}-\$\{toString uid\}-1$")
        self.assertRegex(line.group(2), r"^@\$\{toString hostGid\}-\$\{toString uid\}-1$")

    def test_the_probe_tries_exactly_that_form(self):
        probe = read("idmap-probe.sh")
        self.assertIn('"idmap=uids=@$ouid-$agent-1;gids=@$ogid-$agent-1"', probe)

    def test_the_probe_keeps_its_own_log(self):
        self.assertIn("/var/tmp/idmap-probe.log", read("idmap-probe.sh"))


if __name__ == "__main__":
    unittest.main()
