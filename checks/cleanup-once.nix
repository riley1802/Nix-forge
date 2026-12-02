# The one-time cleanup (modules/core/cleanup-once.nix) in a test VM, run by
# `nix flake check`. A stand-in llama-server on 8085 and a stand-in old
# voice folder. First, with a client connected and a process inside the
# folder, both jobs must leave everything alone. Then, with both gone, the
# server must be stopped, the folder deleted, its -tts neighbour kept, and
# neither job may run a third time.
{ pkgs }:
let
  # A process named llama-server, with the real server's arguments.
  fakeLlama = pkgs.writeScriptBin "llama-server" ''
    #!${pkgs.python3}/bin/python3
    import socketserver, time

    class H(socketserver.BaseRequestHandler):
        def handle(self):
            time.sleep(3600)

    socketserver.ThreadingTCPServer.allow_reuse_address = True
    socketserver.ThreadingTCPServer(("127.0.0.1", 8085), H).serve_forever()
  '';
in
pkgs.testers.runNixOSTest {
  name = "cleanup-once";
  nodes.machine = {
    imports = [ ../modules/core/cleanup-once.nix ];
    environment.systemPackages = [ fakeLlama ];
  };

  testScript = ''
    machine.wait_for_unit("multi-user.target")
    # At boot there was nothing to do; both jobs finished and stamped.
    machine.succeed("test -e /var/lib/nix-forge-once/stop-gemma-8085")
    machine.succeed("test -e /var/lib/nix-forge-once/delete-old-voice")
    machine.succeed("rm -r /var/lib/nix-forge-once")

    machine.succeed("install -d -o nobody -g nogroup /var/lib/jarvis-voice/venv/bin /var/lib/jarvis-voice-tts")
    machine.succeed("echo log > /var/lib/jarvis-voice/service.log && echo keep > /var/lib/jarvis-voice-tts/keep")
    machine.succeed("systemd-run --unit=fake-llama llama-server --host 127.0.0.1 --port 8085 -m /home/rileyt/models/gemma-4-E2B-it-Q4_K_M.gguf -c 8192")
    machine.wait_for_open_port(8085)
    machine.succeed("systemd-run --unit=fake-client ${pkgs.python3}/bin/python3 -c 'import socket,time; s=socket.create_connection((\"127.0.0.1\",8085)); time.sleep(3600)'")
    machine.succeed("systemd-run --unit=fake-user --working-directory=/var/lib/jarvis-voice/venv sleep 3600")
    machine.wait_until_succeeds("ss -Htn state established '( sport = :8085 )' | grep -q .")

    # In use: both jobs leave things alone and do not stamp.
    machine.succeed("systemctl restart cleanup-stop-gemma-8085 cleanup-delete-old-voice")
    machine.succeed("systemctl is-active fake-llama")
    machine.succeed("test -d /var/lib/jarvis-voice")
    machine.fail("test -e /var/lib/nix-forge-once/stop-gemma-8085")
    machine.fail("test -e /var/lib/nix-forge-once/delete-old-voice")
    print(machine.succeed("journalctl -o cat -u cleanup-stop-gemma-8085 -u cleanup-delete-old-voice"))

    # Free: the server is stopped and the folder deleted.
    machine.succeed("systemctl stop fake-client fake-user")
    machine.wait_until_fails("ss -Htn state established '( sport = :8085 )' | grep -q .")
    machine.succeed("systemctl restart cleanup-stop-gemma-8085 cleanup-delete-old-voice")
    machine.fail("pgrep -x llama-server")
    machine.wait_for_closed_port(8085)
    machine.fail("test -e /var/lib/jarvis-voice")
    machine.succeed("grep -qx keep /var/lib/jarvis-voice-tts/keep")
    machine.succeed("test -e /var/lib/nix-forge-once/stop-gemma-8085")
    machine.succeed("test -e /var/lib/nix-forge-once/delete-old-voice")
    print(machine.succeed("journalctl -o cat -u cleanup-stop-gemma-8085 -u cleanup-delete-old-voice"))

    # Never again: the stamp stops a third run.
    machine.succeed("install -d /var/lib/jarvis-voice")
    machine.succeed("systemctl restart cleanup-delete-old-voice")
    machine.succeed("test -d /var/lib/jarvis-voice")
  '';
}
