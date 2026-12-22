# Boots a small machine with the status page and the phone alerts, plus a
# second one standing in for the Pi, and checks what they report and send.
{ pkgs }:
let
  # A container like Crawl4AI: Podman publishes it on a loopback port and
  # forwards that port into its own network.
  webImage = pkgs.dockerTools.buildLayeredImage {
    name = "web";
    tag = "test";
    contents = [ pkgs.python3 ];
    config.Cmd = [
      "python3"
      "-m"
      "http.server"
      "8080"
    ];
  };
in
pkgs.testers.runNixOSTest {
  name = "whats-running";

  nodes = {
    # Another computer the alerts watch, like the Pi's Pi-hole.
    pi = {
      networking.firewall.allowedTCPPorts = [ 8000 ];
      systemd.services.web = {
        wantedBy = [ "multi-user.target" ];
        serviceConfig.ExecStart = "${pkgs.python3}/bin/python3 -m http.server 8000 --directory /etc";
      };
    };

    machine =
      { pkgs, nodes, ... }:
      {
        imports = [
          ../modules/monitoring/whats-running/whats-running.nix
          ../modules/monitoring/status-pages.nix
          ../modules/system/settings.nix
          ../modules/system/podman.nix
          # Hubs whose options the modules above add to (both stay off here).
          ../modules/network/tailscale.nix
          ../modules/monitoring/homepage.nix
          ./whats-running-ntfy.nix
        ];
        my = {
          tailnetHost = "machine.example";
          system.podman.enable = true;
          monitoring = {
            status-pages.enable = true;
            whats-running = {
              enable = true;
              alerts = {
                enable = true;
                tokenFile = "/etc/ntfy-test-token";
                # Fast looks, so the test doesn't wait minutes.
                interval = 5;
                after = 2;
                # Long enough for the container to start, like a real boot.
                bootGrace = 90;
                ignore = [ "selfreport.service" ];
              };
              checks = {
                "Node exporter" = {
                  url = "http://127.0.0.1:9100/metrics";
                  unit = "prometheus-node-exporter.service";
                };
                Quiet = {
                  url = "http://127.0.0.1:8001/";
                  unit = "quiet.service";
                };
                Pi.url = "http://${nodes.pi.networking.primaryIPAddress}:8000/";
                Container = {
                  url = "http://127.0.0.1:8002/";
                  unit = "podman-web.service";
                };
              };
            };
          };
        };

        systemd.services = {
          # Runs, but can be made to hang without crashing.
          quiet = {
            wantedBy = [ "multi-user.target" ];
            serviceConfig.ExecStart = "${pkgs.python3}/bin/python3 -m http.server 8001 --bind 127.0.0.1 --directory /etc";
          };
          # Fails when started.
          crashy.serviceConfig = {
            Type = "oneshot";
            ExecStart = "${pkgs.coreutils}/bin/false";
          };
          # Fails too, but tells the phone itself, so the alerts ignore it.
          selfreport.serviceConfig = {
            Type = "oneshot";
            ExecStart = "${pkgs.coreutils}/bin/false";
          };
        };

        virtualisation.oci-containers.containers.web = {
          image = "web:test";
          imageFile = webImage;
          ports = [ "127.0.0.1:8002:8080" ];
        };

        users.users.alice.isNormalUser = true;
        # A real login session for the hand-run script, as a terminal would have.
        security.pam.services.su.startSession = true;
        environment.systemPackages = [ pkgs.python3 ];
        virtualisation.memorySize = 3072;
      };
  };

  testScript =
    { nodes, ... }:
    ''
      import json, time

      def state():
          return json.loads(machine.succeed("curl -sf http://127.0.0.1:8098/state.json"))

      def find(name):
          s = state()
          for group in ("you", "system", "program", "rest"):
              for item in s[group]:
                  if item["name"] == name:
                      return group, item
          return None, None

      def until(check, seconds=120):
          with machine.nested("waiting for the page to notice"):
              retry(lambda _: check(), seconds)

      def phone():
          """Every message on the topic, as the phone would read them."""
          _, out = machine.execute("curl -s -w ' HTTP%{http_code}' -u phone:vm-phone-word 'http://127.0.0.1:2586/uptime/json?poll=1&since=all'")
          out, status = out.rsplit(" HTTP", 1)
          assert status.strip() == "200", "ntfy answered " + status + ": " + out[-200:]
          return [json.loads(l) for l in out.splitlines() if l.strip()]

      def titles():
          return [m.get("title") for m in phone()]

      def wait_message(title, seconds=120):
          with machine.nested("waiting for the phone to get: " + title):
              retry(lambda _: title in titles(), seconds)
          return [m for m in phone() if m.get("title") == title][-1]

      start_all()
      pi.wait_for_open_port(8000)
      machine.wait_for_unit("whats-running.service")
      machine.wait_for_unit("ntfy-sh.service")
      machine.wait_for_unit("whats-running-alert.service")
      machine.wait_for_open_port(9100)
      machine.wait_for_open_port(8001)
      machine.wait_for_unit("podman-web.service")
      machine.wait_until_succeeds("curl -sf http://127.0.0.1:8002/ >/dev/null")
      # The collector's first look takes a moment after boot.
      machine.wait_until_succeeds("curl -sf http://127.0.0.1:8098/state.json")

      with subtest("page is served"):
          assert "What's running" in machine.succeed("curl -sf http://127.0.0.1:8098/")

      with subtest("a NixOS service is traced to the file that turns it on"):
          until(lambda: "2586" in str(find("ntfy-sh")))
          group, item = find("ntfy-sh")
          assert group == "system", (group, item)
          assert item["from"] == "checks/whats-running-ntfy.nix", item

      with subtest("a service turned on by a nested option shows its NixOS module"):
          until(lambda: "9100" in str(find("prometheus-node-exporter")))
          group, item = find("prometheus-node-exporter")
          assert group == "system", (group, item)
          assert item["from"] == "NixOS: services/monitoring/prometheus/exporters.nix", item

      with subtest("our own unit is traced to its file"):
          group, item = find("whats-running")
          assert item["from"] == "modules/monitoring/whats-running/whats-running.nix", item

      with subtest("the alerter signs in to ntfy without sending anything"):
          machine.wait_until_succeeds("journalctl -u whats-running-alert | grep -q \"ntfy sign-in works, as user 'apps'\"")
          assert phone() == [], phone()

      with subtest("the alerter runs with no rights, in its sandbox"):
          pid = machine.succeed("systemctl show -p MainPID --value whats-running-alert").strip()
          uid = machine.succeed("stat -c %u /proc/" + pid).strip()
          assert uid != "0", uid
          allow = machine.succeed("systemctl show -p IPAddressAllow --value whats-running-alert")
          machine.log("IPAddressAllow: " + allow)
          assert "${nodes.pi.networking.primaryIPAddress}" in allow, allow
          assert "10.88.0.0/16" in allow, allow
          deny = set(machine.succeed("systemctl show -p IPAddressDeny --value whats-running-alert").split())
          machine.log("IPAddressDeny: " + str(deny))
          assert deny in ({"any"}, {"0.0.0.0/0", "::/0"}), deny
          # The token file stays root-only; the unit gets the token line alone,
          # never the phone's password.
          machine.fail("su - alice -c 'cat /etc/ntfy-test-token'")
          copy = "/run/whats-running-alert/ntfy-token"
          assert machine.succeed("stat -c '%a %u' " + copy).split() == ["400", uid], machine.succeed("stat -c '%a %u' " + copy)
          held = machine.succeed("cat " + copy)
          assert held.startswith("apps_token") and "phone" not in held and len(held.splitlines()) == 1, "token copy holds more than the token"
          machine.fail("su - alice -c 'cat " + copy + "'")
          # No systemd credential either (systemctl show can't print that property).
          machine.fail("systemctl cat whats-running-alert | grep -q LoadCredential")
          machine.fail("test -e /run/credentials/whats-running-alert.service")
          machine.succeed("test -d /var/lib/private/whats-running-alert")

      with subtest("all addresses answer, including the other computer and a Podman container through the address filter"):
          def report():
              return json.loads(machine.succeed("cat /run/whats-running-alert/checks.json"))
          until(lambda: report()["checks"] == 4)
          time.sleep(12)
          assert report()["failing"] == [], report()
          assert state()["alerts"]["checks"] == 4, state()["alerts"]
          assert phone() == [], phone()

      with subtest("a stopped service with an address is told once, and its return quietly"):
          machine.succeed("systemctl stop prometheus-node-exporter.service")
          m = wait_message("Node exporter is down")
          assert m["priority"] == 4, m
          assert "no answer" in m["message"], m
          # A restart of the alerter doesn't tell it again.
          machine.succeed("systemctl restart whats-running-alert.service")
          time.sleep(20)
          assert titles().count("Node exporter is down") == 1, titles()
          machine.succeed("systemctl start prometheus-node-exporter.service")
          m = wait_message("Node exporter is back")
          assert m["priority"] == 2, m

      with subtest("a crash is told"):
          machine.fail("systemctl start crashy.service")
          m = wait_message("crashy is down")
          assert m["message"] == "crashy: crashed", m
          machine.succeed("systemctl reset-failed crashy.service")
          wait_message("crashy is back")

      with subtest("a unit on the ignore list is not told"):
          machine.fail("systemctl start selfreport.service")
          time.sleep(25)
          assert not any("selfreport" in json.dumps(m) for m in phone()), phone()
          machine.succeed("systemctl reset-failed selfreport.service")

      with subtest("a service that runs but hangs is told, and marked on the page"):
          pid = machine.succeed("systemctl show -p MainPID --value quiet").strip()
          machine.succeed("kill -STOP " + pid)
          m = wait_message("Quiet is down", 180)
          assert "timed out" in m["message"], m
          until(lambda: find("quiet")[1]["status"] == "Not answering")
          assert "Quiet is not answering" in state()["problems"], state()["problems"]
          machine.succeed("kill -CONT " + pid)
          wait_message("Quiet is back", 180)

      with subtest("the other computer going quiet is told by name"):
          pi.succeed("systemctl stop web.service")
          m = wait_message("Pi is down")
          assert "no answer" in m["message"], m
          pi.succeed("systemctl start web.service")
          wait_message("Pi is back")

      with subtest("a hand-run script is marked, and its arguments stay private"):
          machine.succeed("echo 'import time; time.sleep(600)' > /home/alice/mine.py")
          machine.succeed("su - alice -c 'python3 mine.py --token=HUSH123 >/dev/null 2>&1 &'")
          machine.wait_until_succeeds("pgrep -f mine.py")
          with machine.nested("waiting for the script to be listed"):
              retry(lambda _: "mine.py" in json.dumps(state()["you"]), 90)
          items = [i for i in state()["you"] if i["from"] == "~/mine.py"]
          assert items and items[0]["status"] == "Not in config", state()["you"]
          assert "HUSH123" not in machine.succeed("cat /run/whats-running/state.json")

      with subtest("a stopped service is a problem on the page"):
          machine.succeed("systemctl stop ntfy-sh.service")
          until(lambda: "ntfy-sh is not running" in state()["problems"])
          machine.succeed("systemctl start ntfy-sh.service")
          machine.wait_for_open_port(2586)

      with subtest("nothing is falsely reported down"):
          until(lambda: state()["problems"] == ["1 not in your config"])

      machine.log("phone got: " + json.dumps(titles()))
      machine.log(json.dumps(state(), indent=1))
    '';
}
