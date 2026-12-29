# Boots a small machine with the Rust server's units and a stand-in for the
# game, and checks that it runs only while Minty says Rust is open.
{ pkgs }:
let
  # Stands in for the game: its RCON, its log lines, and no save on SIGINT.
  game =
    pkgs.writers.writePython3Bin "fake-rust" { libraries = [ pkgs.python3Packages.websockets ]; }
      ''
        import asyncio
        import json
        import os
        import signal
        import websockets


        async def rcon(ws):
            async for raw in ws:
                ask = json.loads(raw)
                if ask["Message"] == "server.save":
                    await asyncio.sleep(2)
                    print("Saved 5 ents", flush=True)
                    print("Saving complete", flush=True)
                answer = {"Identifier": ask["Identifier"], "Message": "ok"}
                await ws.send(json.dumps(answer))


        async def main():
            quit = asyncio.Event()
            asyncio.get_running_loop().add_signal_handler(signal.SIGINT, quit.set)
            async with websockets.serve(rcon, "127.0.0.1", 28016):
                if not os.path.exists("/run/slow-map"):
                    print("Server startup complete", flush=True)
                await quit.wait()
                print("game: quitting", flush=True)

        asyncio.run(main())
      '';
in
pkgs.testers.runNixOSTest {
  name = "rust-server-minty";

  nodes.machine =
    { lib, pkgs, ... }:
    {
      imports = [
        ../modules/gaming/rust-server.nix
        ../modules/system/settings.nix
        # Hubs whose options the module reads or adds to (both stay off here).
        ../modules/network/tailscale.nix
        ../modules/monitoring/homepage.nix
        ../modules/monitoring/whats-running/whats-running.nix
      ];
      assertions = lib.mkForce [ ]; # it wants Tailscale on
      my = {
        user = "alice";
        tailnetHost = "machine.example";
        gaming.rust-server = {
          enable = true;
          stopAfter = 12; # 2 minutes on the desktop
        };
      };
      users.users.alice.isNormalUser = true;
      systemd.services = {
        # No Steam and no internet in here.
        rust-server-update.serviceConfig.ExecStart = lib.mkForce "${pkgs.coreutils}/bin/true";
        rust-server.serviceConfig = {
          ExecStartPre = lib.mkForce [ ];
          ExecStart = lib.mkForce "${game}/bin/fake-rust";
        };
      };
    };

  testScript = ''
    def state(unit):
        return machine.execute(f"systemctl show -p ActiveState --value {unit}")[1].strip()

    def minty_open():
        """The watcher's SSH line, without the SSH: a line every 3 seconds."""
        machine.succeed("systemd-run --unit=minty --uid=alice sh -c "
                        "'while echo open; do /run/current-system/sw/bin/sleep 3; done | /run/current-system/sw/bin/rust-server-minty-open'")

    def off(seconds):
        machine.wait_until_succeeds("systemctl show -p ActiveState --value rust-server | grep -qx inactive", seconds)
        machine.wait_until_succeeds("systemctl show -p ActiveState --value rust-server-minty | grep -qx inactive", 15)

    machine.wait_for_unit("multi-user.target")

    def game_log():
        return machine.succeed("journalctl -u rust-server -o cat --no-pager")

    machine.succeed("install -d /var/lib/rust-server && echo -n test > /var/lib/rust-server/rcon-password")

    with subtest("off after a boot"):
        machine.wait_for_unit("rust-server-minty.path")
        assert state("rust-server") == "inactive"
        assert state("rust-server-minty") == "inactive"

    with subtest("Rust opens on Minty: the server starts, and stays past the limit"):
        minty_open()
        machine.wait_until_succeeds("systemctl is-active rust-server", 15)
        assert state("rust-server-apply") == "activating"
        machine.sleep(18)
        assert state("rust-server") == "active"

    with subtest("Minty goes quiet: the server stops after the limit, not before"):
        machine.succeed("systemctl stop minty")
        machine.sleep(5)
        assert state("rust-server") == "active"
        off(30)
        assert state("rust-server-apply") == "inactive"

    with subtest("the world was saved before the game was told to quit"):
        out = game_log()
        assert out.index("Saving complete") < out.index("game: quitting"), out
        assert "the world is on disk" in out, out

    with subtest("Rust opens again: it starts again"):
        minty_open()
        machine.wait_until_succeeds("systemctl is-active rust-server", 15)

    with subtest("a Stop by hand holds while Rust is still open"):
        machine.succeed("systemctl stop rust-server")
        machine.sleep(7)
        assert state("rust-server") == "inactive"
        machine.succeed("systemctl stop minty")
        off(40)

    with subtest("a start without Minty ends by itself"):
        machine.succeed("systemctl start rust-server")
        assert state("rust-server-minty") == "active"
        off(40)

    with subtest("a stop while the map loads doesn't touch the save"):
        machine.succeed("touch /run/slow-map")
        saves = game_log().count("Saving complete")
        machine.succeed("systemctl start rust-server; sleep 2; systemctl stop rust-server")
        assert game_log().count("Saving complete") == saves
        assert "still starting, nothing to save" in game_log()
        machine.succeed("rm /run/slow-map")

    with subtest("a crash doesn't wait for a save"):
        machine.succeed("systemctl start rust-server; sleep 2; systemctl kill -s KILL rust-server")
        machine.wait_until_succeeds("systemctl show -p SubState --value rust-server | grep -q auto-restart", 5)
        machine.succeed("systemctl stop rust-server")

    failed = machine.succeed("systemctl --failed --no-legend --plain | grep rust || true")
    assert failed.strip() == "", failed
  '';
}
