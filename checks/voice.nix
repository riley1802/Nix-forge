# Ears, brain and voice (modules/apps/voice) on a test machine: the real units,
# the real Moonshine and Piper models and real English speech. Qwen4 is a
# stand-in that only checks how it is asked. Home Assistant starts empty and
# must end up with all three picked, without anyone touching its page.
{ pkgs }:
let
  inherit (pkgs) lib;
  standIn = ./voice-qwen4.py;
  moonshine = pkgs.callPackage ../packages/moonshine-voice.nix { };
  # Charles Dickens, A Tale of Two Cities (1859), read by a person. It comes
  # with Moonshine's library.
  speech = "${moonshine}/${pkgs.python3.sitePackages}/moonshine_voice/assets/two_cities.wav";
  words = "It was the best of times, it was the worst of times, it was the age of wisdom, it was the age of foolishness, it was the epoch of belief, it was the epoch of incredulity, it was the season of Light, it was the season of Darkness, it was the spring of hope, it was the winter of despair, we had everything before us, we had nothing before us, we were all going direct to Heaven, we were all going direct the other way, in short, the period was so far like the present period, that some of its noisiest authorities insisted on its being received, for good or for evil, in the superlative degree of comparison only.";
in
pkgs.testers.runNixOSTest {
  name = "voice";
  globalTimeout = 1500;
  nodes.desktop =
    { ... }:
    {
      imports = [
        ../modules/apps/home-assistant.nix
        ../modules/apps/voice/voice.nix
        ../modules/system/settings.nix
      ];
      # Stand-ins for the parts of this repo the two modules touch.
      options = {
        my.monitoring = lib.mkOption {
          type = lib.types.attrsOf lib.types.raw;
          default = { };
        };
        my.agents = lib.mkOption {
          type = lib.types.attrsOf lib.types.raw;
          default = { };
        };
        age = lib.mkOption {
          type = lib.types.attrsOf lib.types.raw;
          default = { };
        };
      };
      config = {
        age.secrets.qwen4-api-key.path = "/etc/qwen4-key";
        environment.etc.qwen4-key.text = "test-key\n";
        my = {
          user = "tester";
          tailnetHost = "desktop.test";
          lanInterface = "eth1";
          monitoring = lib.mkForce {
            homepage.link = {
              card = _: _: { };
              icon = name: name;
              plain = _: _: "";
              local = _: _: "";
            };
          };
          agents = {
            qwen4-3050.enable = true;
            qwen4.servers."3050".port = 8090;
          };
          apps = {
            home-assistant.enable = true;
            voice.enable = true;
          };
        };
        systemd.services.qwen4-stand-in = {
          wantedBy = [ "multi-user.target" ];
          serviceConfig.ExecStart = "${
            pkgs.python3.withPackages (ps: [ ps.aiohttp ])
          }/bin/python -u ${standIn}";
        };
        virtualisation = {
          cores = 4;
          memorySize = 6144;
        };
      };
    };
  testScript = ''
    import json

    desktop.wait_for_unit("moonshine.service")
    for port in (10200, 10300, 8092, 8090):
        desktop.wait_for_open_port(port, timeout=300)

    print(desktop.succeed("grep -m1 'model name' /proc/cpuinfo; nproc"))
    with subtest("Moonshine understands real speech"):
        print(desktop.succeed(
            "voice-check --no-brain --max-wrong 0.08 --wav ${speech} --expect '${words}' 2>&1", timeout=300))
    with subtest("Piper, Moonshine and the way to Qwen4, end to end"):
        for question in ("How far away is the moon?", "Set a timer for twenty minutes.",
                         "What should I make for dinner tonight?", "Turn off the desk light in the office."):
            print(desktop.succeed(f"voice-check --max-wrong 0.3 --question '{question}' 2>&1", timeout=300))
    with subtest("Qwen4 is asked not to think, with its key"):
        desktop.fail("journalctl -u qwen4-stand-in | grep BAD")
        desktop.succeed("journalctl -u qwen4-stand-in | grep good")

    with subtest("Nothing but this computer reaches them"):
        print(desktop.succeed("ss -Hltn | grep -E ':(10200|10300|8092) '"))
        desktop.fail("ss -Hltn | grep -E ':(10200|10300|8092) ' | grep -v 127.0.0.1:")
        desktop.fail("curl -sS -m 5 -X POST -H 'Origin: http://example.com' --json '{}' -f http://127.0.0.1:8092/v1/chat/completions")

    with subtest("What was said isn't in the log"):
        desktop.fail("journalctl -u moonshine -u qwen4-bridge -u wyoming-piper-ryan | grep -iE 'moon\\?|dinner|worst of times'")

    with subtest("Home Assistant picks the three by itself"):
        desktop.wait_until_succeeds("curl -fsS http://127.0.0.1:8123/manifest.json", timeout=600)
        store = "/var/lib/hass/.storage/assist_pipeline.pipelines"
        desktop.wait_until_succeeds(f"grep -q en_US-ryan-high {store}", timeout=600)
        (pipeline,) = json.loads(desktop.succeed(f"cat {store}"))["data"]["items"]
        print(pipeline)
        assert pipeline["stt_engine"] == "stt.moonshine", pipeline
        assert pipeline["tts_engine"] == "tts.piper", pipeline
        assert pipeline["conversation_engine"].startswith("conversation.qwen4"), pipeline
        assert pipeline["prefer_local_intents"], pipeline

    with subtest("A choice made on the page survives a restart"):
        desktop.succeed("systemctl stop home-assistant",
                        f"sed -i 's/en_US-ryan-high/en_US-joe-medium/' {store}",
                        "systemctl start home-assistant")
        desktop.wait_until_succeeds("curl -fsS http://127.0.0.1:8123/manifest.json", timeout=600)
        desktop.sleep(40)
        desktop.succeed(f"grep -q en_US-joe-medium {store}")
        assert desktop.succeed("grep -c '\"domain\": *\"wyoming\"' /var/lib/hass/.storage/core.config_entries").strip() == "2"

    print(desktop.succeed("journalctl -u home-assistant -p warning --no-pager | cut -c1-240 | tail -30"))
    print(desktop.succeed("systemctl show moonshine wyoming-piper-ryan qwen4-bridge -p Id -p MemoryPeak -p NRestarts"))
  '';
}
