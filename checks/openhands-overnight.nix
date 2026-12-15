# The OpenHands module's tests. First the night script (modules/services/openhands/overnight) against stand-ins: a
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
    # The tools both images get: the list, the build scripts and the Containerfile they make.
    mkdir -p repo/modules/services/openhands
    cp -r ${../modules/services/openhands/image} repo/modules/services/openhands/image
    cp ${../modules/services/openhands/test_image_tools.py} repo/modules/services/openhands/test_image_tools.py
    chmod -R u+w repo
    python3 -B repo/modules/services/openhands/test_image_tools.py
    # The skills both copies load.
    mkdir -p repo/agent-skills
    cp -r ${../agent-skills/skills} repo/agent-skills/skills
    cp ${../agent-skills/riley-core.md} repo/agent-skills/riley-core.md
    cp -r ${../modules/services/openhands/skills} repo/modules/services/openhands/skills
    cp -r ${../modules/services/openhands/notes} repo/modules/services/openhands/notes
    cp ${../modules/services/openhands/make-skills.sh} repo/modules/services/openhands/make-skills.sh
    cp ${../modules/services/openhands/day-pull-requests.md} repo/modules/services/openhands/day-pull-requests.md
    cp ${../modules/services/openhands/test_skills.py} repo/modules/services/openhands/test_skills.py
    chmod -R u+w repo
    python3 -B repo/modules/services/openhands/test_skills.py
    cp ${../modules/services/openhands/configure.py} configure.py
    cp ${../modules/services/openhands/test_configure.py} test_configure.py
    python3 -B test_configure.py
    # verify-boundaries.sh's checks against configure.py, without containers.
    cp ${../modules/services/openhands/verify-boundaries.sh} verify-boundaries.sh
    cp ${../modules/services/openhands/test_verify_boundaries.py} test_verify_boundaries.py
    python3 -B test_verify_boundaries.py
    # openhands-verify.service's runner: waits for a night run, quiet on a pass.
    cp ${../modules/services/openhands/verify-run.sh} verify-run.sh
    cp ${../modules/services/openhands/test_verify_run.py} test_verify_run.py
    python3 -B test_verify_run.py
    cp ${../modules/services/openhands/repo-copies.sh} repo-copies.sh
    cp ${../modules/services/openhands/test_repo_copies.py} test_repo_copies.py
    python3 -B test_repo_copies.py
    cp ${../modules/services/openhands/openhands.nix} openhands.nix
    cp ${../modules/services/openhands/idmap-probe.sh} idmap-probe.sh
    cp ${../modules/services/openhands/test_idmap.py} test_idmap.py
    python3 -B test_idmap.py
    cp ${../modules/services/openhands/network-ensure.sh} network-ensure.sh
    cp ${../modules/services/openhands/test_networks.py} test_networks.py
    python3 -B test_networks.py
    cp ${../modules/services/openhands/tailnet-check.sh} tailnet-check.sh
    cp ${../modules/services/openhands/ntfy-alert.sh} ntfy-alert.sh
    cp ${../modules/services/openhands/test_tailnet_check.py} test_tailnet_check.py
    python3 -B test_tailnet_check.py
    python3 -B overnight/test_overnight.py
    TRIGGER_SCRIPT=${../minty/overnight-agent/overnight-trigger.sh} python3 -B overnight/test_host.py
    touch $out
  ''
