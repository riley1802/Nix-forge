# Boots a small machine with the status page and checks what it reports.
{ pkgs }:
pkgs.testers.runNixOSTest {
  name = "whats-running";

  nodes.machine =
    { pkgs, ... }:
    {
      imports = [
        ../modules/services/whats-running/whats-running.nix
        ../modules/services/uptime-kuma.nix
      ];
      my.services.whats-running.enable = true;
      my.services.uptime-kuma.enable = true;
      users.users.alice.isNormalUser = true;
      # A real login session for the hand-run script, as a terminal would have.
      security.pam.services.su.startSession = true;
      environment.systemPackages = [ pkgs.python3 ];
      virtualisation.memorySize = 2048;
    };

  testScript = ''
    import json

    def state():
        return json.loads(machine.succeed("curl -sf http://127.0.0.1:8098/state.json"))

    def find(name):
        s = state()
        for group in ("you", "system", "program", "rest"):
            for item in s[group]:
                if item["name"] == name:
                    return group, item
        return None, None

    def until(check):
        with machine.nested("waiting for the page to notice"):
            retry(lambda _: check())

    machine.wait_for_unit("whats-running.service")
    machine.wait_for_unit("uptime-kuma.service")
    machine.wait_for_open_port(3001)

    with subtest("page is served"):
        assert "What's running" in machine.succeed("curl -sf http://127.0.0.1:8098/")

    with subtest("a NixOS service is traced to the file that turns it on"):
        until(lambda: "3001" in str(find("uptime-kuma")))
        group, item = find("uptime-kuma")
        assert group == "system", (group, item)
        assert item["from"] == "modules/services/uptime-kuma.nix", item

    with subtest("our own unit is traced to its file"):
        group, item = find("whats-running")
        assert item["from"] == "modules/services/whats-running/whats-running.nix", item

    with subtest("a hand-run script is marked, and its arguments stay private"):
        machine.succeed("echo 'import time; time.sleep(600)' > /home/alice/mine.py")
        machine.succeed("su - alice -c 'python3 mine.py --token=HUSH123 >/dev/null 2>&1 &'")
        machine.wait_until_succeeds("pgrep -f mine.py")
        machine.log(machine.succeed("cat /proc/$(pgrep -nf mine.py)/cgroup"))
        with machine.nested("waiting for the script to be listed"):
            retry(lambda _: "mine.py" in json.dumps(state()["you"]), 90)
        items = [i for i in state()["you"] if i["from"] == "~/mine.py"]
        assert items and items[0]["status"] == "Not in config", state()["you"]
        assert "HUSH123" not in machine.succeed("cat /run/whats-running/state.json")

    with subtest("a stopped service is a problem"):
        machine.succeed("systemctl stop uptime-kuma.service")
        until(lambda: "uptime-kuma is not running" in state()["problems"])

    with subtest("nothing is falsely reported down"):
        assert state()["problems"] == ["uptime-kuma is not running", "1 not in your config"], state()["problems"]

    machine.log(json.dumps(state(), indent=1))
  '';
}
