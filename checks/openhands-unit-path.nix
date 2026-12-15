# Runs each OpenHands unit's start command with the PATH systemd gives that
# unit on the desktop, every program on it swapped for a stand-in that does
# nothing. A bare command the unit's PATH does not have (#114: plain `bash` in
# openhands-network-*) fails here with 127 instead of at a deploy. Other exit
# codes are fine: the stand-ins print nothing, so a script may stop early.
# Run by `nix flake check`, and so by check.yml.
{ pkgs, nixos }:
let
  inherit (pkgs) lib;
  services = nixos.systemd.services;
  units = lib.filter (name: services ? ${name}) [
    "openhands-network-day"
    "openhands-network-night"
    "openhands-image-day"
    "openhands-image-night"
    "openhands-tailnet-check"
    "openhands-tailnet-alert"
    "openhands-repo-copies"
    "openhands-phone-key"
    "openhands-verify"
  ];
  arg = lib.escapeShellArg;
  check =
    name:
    let
      service = services.${name};
      env = lib.mapAttrsToList (k: v: arg "${k}=${toString v}") (
        removeAttrs service.environment [ "PATH" ]
      );
    in
    "check_unit ${arg name} ${arg service.environment.PATH} ${arg (toString service.serviceConfig.ExecStart)} ${lib.concatStringsSep " " env}";
in
pkgs.runCommand "openhands-unit-path" { } ''
  stub_shell=${pkgs.bash}/bin/bash
  stub_cat=${pkgs.coreutils}/bin/cat
  failed=0

  # name, the unit's PATH, its ExecStart, then its environment as K=V.
  # Prints ok, or FAILED with the output; returns 1 on a missing command.
  check_unit() {
    local name="$1" path="$2" exec="$3" work="$PWD/run/$1" stubpath="" d f i=0 rc
    shift 3
    mkdir -p "$work/stubs" "$work/state/night/phone" "$work/state/ssh" "$work/repos"
    IFS=: read -ra dirs <<<"$path"
    for d in "''${dirs[@]}"; do
      i=$((i + 1))
      mkdir -p "$work/stubs/$i"
      if [ -d "$d" ]; then
        for f in "$d"/*; do
          [ -x "$f" ] || continue
          # Reads its input, so a pipe into it (verify's `tee`) stays open.
          printf '#!%s\n%s >/dev/null\nexit 0\n' "$stub_shell" "$stub_cat" >"$work/stubs/$i/''${f##*/}"
          chmod +x "$work/stubs/$i/''${f##*/}"
        done
      fi
      stubpath="$stubpath''${stubpath:+:}$work/stubs/$i"
    done
    echo "ssh-ed25519 AAAAstandin host" >"$work/host_key.pub"
    echo "apps_token = standin" >"$work/ntfy-token"
    read -ra cmd <<<"$exec"
    (cd "$work" && timeout 60 env -i HOME="$work" "$@" PATH="$stubpath" \
      OPENHANDS_STATE="$work/state" HOST_KEY_FILE="$work/host_key.pub" \
      REPOS_DIR="$work/repos" NTFY_TOKEN_FILE="$work/ntfy-token" NTFY_URL=http://127.0.0.1:9 \
      WAIT_SECONDS=0 RETRY_EVERY=0 "''${cmd[@]}" </dev/null) >"$work/out" 2>&1
    rc=$?
    if [ "$rc" -eq 127 ] || grep -q "command not found" "$work/out"; then
      echo "FAILED $name: a command is not on its PATH (exit $rc)"
      sed 's/^/  | /' "$work/out"
      return 1
    fi
    echo "ok $name (exit $rc, no missing command)"
  }

  # The checker itself: a bare `bash` with coreutils only must be caught.
  printf 'set -e\nbash -c true\n' >selftest.sh
  if check_unit selftest ${pkgs.coreutils}/bin "$stub_shell $PWD/selftest.sh" >selftest.out; then
    echo "FAILED: the check did not catch a bare bash"
    cat selftest.out
    exit 1
  fi
  echo "ok the check catches a bare bash (self-test)"

  ${lib.concatMapStringsSep "\n" (name: "${check name} || failed=1") units}

  echo "${toString (lib.length units)} unit(s) checked"
  [ "$failed" -eq 0 ] || exit 1
  touch $out
''
