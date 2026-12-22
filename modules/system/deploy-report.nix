# Deploy report: after each Comin deployment, check what actually happened on
# this machine and post it to GitHub as the commit status "deploy/desktop" on
# the commit Comin deployed. Plain code, no AI.
#
# Checks, in order:
#   1. Comin says the deployment finished ("done", not "failed").
#   2. /run/current-system is the system Comin built for that commit.
#   3. `systemctl --failed` is empty.
# All three pass: success. Anything else: failure, with the reason, and a
# message on the ntfy topic "deploy" (quiet unless something is wrong).
#
# Comin waits for its post-deployment hook before it deploys again, so the
# hook only writes the result to /run/deploy-report/<sha> and queues
# deploy-report@<sha>.service. That unit does the checks and talks to GitHub.
#
# ntfy: published as the "apps" user with apps_token from
# /run/agenix/ntfy-passwords, to the local server (no tailnet needed).
#
# Token: secrets/github-deploy-status.age, a fine-grained GitHub token for
# Nix-forge only, with Commit statuses: read and write. Decrypted at
# /run/agenix/github-deploy-status, root-only.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  repo = "riley1802/Nix-forge";
  context = "deploy/desktop";
  # Services can still be starting right after a switch; wait before looking
  # for failed units so a unit that fails on start is counted.
  settleSeconds = 30;

  hook = pkgs.writeShellScript "comin-post-deployment" ''
    set -eu
    sha="''${COMIN_GIT_SHA:-}"
    case "$sha" in
      "" | *[!0-9a-f]*)
        echo "deploy-report: no usable commit sha from Comin" >&2
        exit 0
        ;;
    esac
    dir=/run/deploy-report/$sha
    ${pkgs.coreutils}/bin/install -d -m 0700 "$dir"
    printf '%s' "''${COMIN_STATUS:-}" > "$dir/status"
    printf '%s' "''${COMIN_ERROR_MSG:-}" > "$dir/error"
    ${pkgs.systemd}/bin/systemctl start --no-block "deploy-report@$sha.service"
  '';

  report = pkgs.writeShellApplication {
    name = "deploy-report";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.jq
      pkgs.systemd
      config.services.comin.package
    ];
    text = ''
      sha="$1"
      dir="/run/deploy-report/$sha"
      comin_status="$(cat "$dir/status" 2>/dev/null || true)"
      comin_error="$(head -n 1 "$dir/error" 2>/dev/null || true)"

      state=success
      description=""

      if [ "$comin_status" != "done" ]; then
        state=failure
        description="Comin deploy $comin_status: $comin_error"
      else
        sleep ${toString settleSeconds}

        # The system Comin built for this commit: newest deployment of it.
        expected="$(comin status --json | jq -r --arg sha "$sha" '
          [.store.deployments[] | select(.generation.selected_commit_id == $sha)]
          | sort_by(.ended_at) | last | .generation.out_path // empty')"
        current="$(readlink -f /run/current-system)"
        failed="$(systemctl --failed --plain --no-legend | cut -d " " -f 1 | paste -sd " " -)"

        if [ -z "$expected" ]; then
          state=failure
          description="Comin has no deployment record for this commit"
        elif [ "$current" != "$expected" ]; then
          state=failure
          description="Running system is not this commit's system"
        elif [ -n "$failed" ]; then
          state=failure
          description="Failed units: $failed"
        else
          description="Deployed; system matches; no failed units"
        fi
      fi

      # GitHub cuts descriptions at 140 characters.
      description="$(printf '%s' "$description" | tr '\n' ' ' | cut -c 1-140)"
      echo "deploy-report: $sha $state: $description"

      body="$(jq -n --arg state "$state" --arg description "$description" --arg context "${context}" \
        '{state: $state, description: $description, context: $context}')"
      # The token goes in through a header file, not the command line, so other
      # users can't read it from the process list.
      curl --fail-with-body --silent --show-error \
        --max-time 30 --retry 5 --retry-all-errors --retry-delay 10 \
        -X POST \
        -H "Accept: application/vnd.github+json" \
        -H "X-GitHub-Api-Version: 2022-11-28" \
        -H @<(printf 'Authorization: Bearer %s\n' "$(tr -d '\r\n' < /run/agenix/github-deploy-status)") \
        --data "$body" \
        "https://api.github.com/repos/${repo}/statuses/$sha" > /dev/null

      if [ "$state" = failure ] && [ -r /run/agenix/ntfy-passwords ]; then
        ntfy_token="$(sed -nE 's/^apps_token[[:space:]]*[=:][[:space:]]*//p' /run/agenix/ntfy-passwords | head -n 1 | tr -d '\r\n')"
        if [ -n "$ntfy_token" ]; then
          curl --fail --silent --show-error --max-time 15 --retry 3 \
            -H @<(printf 'Authorization: Bearer %s\n' "$ntfy_token") \
            -H "Title: Desktop deploy failed (''${sha:0:7})" \
            -H "Priority: high" \
            -H "Tags: warning" \
            --data "$description" \
            http://127.0.0.1:2586/deploy > /dev/null || echo "deploy-report: ntfy publish failed" >&2
        else
          echo "deploy-report: no apps_token in /run/agenix/ntfy-passwords" >&2
        fi
      fi

      rm -rf "$dir"
    '';
  };
in
{
  age.secrets.github-deploy-status = {
    file = ../../secrets/github-deploy-status.age;
    mode = "0400";
    owner = "root";
    group = "root";
  };

  services.comin.postDeploymentCommand = hook;

  systemd.services."deploy-report@" = {
    description = "Report Comin deployment %i to GitHub";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    # A switch must not restart or stop a report that is still running.
    restartIfChanged = false;
    stopIfChanged = false;
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${lib.getExe report} %i";
    };
  };
}
