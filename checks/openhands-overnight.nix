# The night script (modules/services/openhands/overnight) against stand-ins: a
# fake agent server, a fake `gh` and local bare repos, all on loopback inside
# the build sandbox. Run by `nix flake check`, and so by check.yml before
# anything reaches staging.
{ pkgs }:
pkgs.runCommand "openhands-overnight-tests"
  {
    nativeBuildInputs = with pkgs; [
      bash
      curl
      git
      jq
      openssh
      python3
      util-linux
    ];
  }
  ''
    cp -r ${../modules/services/openhands/overnight} overnight
    cp ${../modules/services/openhands/keys.sh} keys.sh
    cp ${../modules/services/openhands/phone-gate.py} phone-gate.py
    cp ${../modules/services/openhands/phone-key.sh} phone-key.sh
    cp ${../modules/services/openhands/test_phone_gate.py} test_phone_gate.py
    python3 -B test_phone_gate.py
    python3 -B overnight/test_overnight.py
    TRIGGER_SCRIPT=${../minty/overnight-agent/overnight-trigger.sh} python3 -B overnight/test_host.py
    touch $out
  ''
