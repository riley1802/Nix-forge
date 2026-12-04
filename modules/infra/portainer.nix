# Portainer CE: a web page to see and manage the Podman containers on the
# desktop. Riley's picks, Dec 2 and Dec 4: Portainer as the container
# dashboard, reached on the tailnet like Grafana (HTTPS on 9443 through
# Tailscale Serve), first admin made in the browser on his phone, with the
# setup code sent to his phone through ntfy.
#
# Version: the portainer-ce image's lts, sts and latest tags all point at
# 2.45.4 (Docker Hub, read Dec 4 2026). The 3.x releases are Business Edition
# only. Pinned by digest so a deploy never pulls something new by surprise.
#
# Portainer has the Podman socket, which is root on this computer. That is
# why it listens on 127.0.0.1 only and the tailnet is the only way in.
# --privileged follows Portainer's Podman install page.
# https://github.com/portainer/portainer-docs/blob/2.45/start/install-ce/server/podman/linux.md
# https://github.com/portainer/portainer-docs/blob/2.45/advanced/reverse-proxy/README.md
#
# First admin: Portainer 2.45 prints a one-time setup code in its log at each
# start while no admin exists, and the setup page asks for it. After 5 minutes
# with no admin, Portainer locks setup until it restarts. So:
#   portainer-setup-code   runs after every start; if no admin exists yet,
#                          it reads the code from this start's log and sends
#                          it to the ntfy topic "deploy".
#   portainer-setup-retry  every 10 minutes, if setup locked with no admin,
#                          restarts Portainer (a fresh code and 5 minutes),
#                          at most 6 times per boot so it can't nag forever.
# Once the admin exists, both do nothing. The code also sits in the journal
# (and so in Loki); it stops working the moment the admin is made.
# https://github.com/portainer/portainer/blob/2.45.4/api/http/security/setuptoken/setuptoken.go
# https://github.com/portainer/portainer/blob/2.45.4/api/adminmonitor/admin_monitor.go
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.infra.portainer;
  url = "https://${config.my.tailnetHost}:${toString cfg.tailnetPort}";
  api = "http://127.0.0.1:${toString cfg.port}/api";
  podman = config.virtualisation.podman.package;
  # The oci-containers unit: "<backend>-<name>".
  container = "podman-portainer";

  # 204: an admin exists. 404: none yet, setup open. 303: none, setup locked.
  adminCheck = ''
    admin_state() {
      curl --silent --output /dev/null --max-time 5 --write-out '%{http_code}' \
        "${api}/users/admin/check" || true
    }
  '';

  setupCode = pkgs.writeShellApplication {
    name = "portainer-setup-code";
    runtimeInputs = [
      pkgs.curl
      pkgs.gnused
      pkgs.coreutils
      podman
    ];
    text = ''
        ${adminCheck}
        state=000
        for _ in $(seq 1 90); do
          state="$(admin_state)"
          case "$state" in
            204) exit 0 ;;
            404) break ;;
          esac
          sleep 2
        done
        if [[ "$state" != 404 ]]; then
          echo "portainer-setup-code: Portainer answered $state, no code sent" >&2
          exit 1
        fi

        # The container is new at every start (--rm), so its log holds only
        # this start's code.
        code="$(podman logs portainer 2>&1 | sed -nE 's/.*setup_token=([0-9a-f]{64}).*/\1/p' | tail -n 1)"
        if [[ -z "$code" ]]; then
          echo "portainer-setup-code: no setup code in the log" >&2
          exit 1
        fi

        token="$(sed -nE 's/^apps_token[[:space:]]*[=:][[:space:]]*//p' /run/agenix/ntfy-passwords | head -n 1 | tr -d '\r\n')"
        if [[ -z "$token" ]]; then
          echo "portainer-setup-code: no apps_token in /run/agenix/ntfy-passwords" >&2
          exit 1
        fi
        curl --fail --silent --show-error --max-time 15 --retry 3 \
          -H @<(printf 'Authorization: Bearer %s\n' "$token") \
          -H "Title: Portainer setup code (5 minutes)" \
          -H "Priority: high" \
          -H "Tags: key" \
          -H "Click: ${url}" \
          --data-binary @- \
          "http://127.0.0.1:2586/${cfg.ntfyTopic}" > /dev/null <<EOF
      $code

      Open ${url} within 5 minutes, make a username and a password of at least 12 characters, and paste this code.
      EOF
        echo "portainer-setup-code: sent to ntfy topic ${cfg.ntfyTopic}"
    '';
  };

  setupRetry = pkgs.writeShellApplication {
    name = "portainer-setup-retry";
    runtimeInputs = [
      pkgs.curl
      pkgs.coreutils
      config.systemd.package
    ];
    text = ''
      ${adminCheck}
      [[ "$(admin_state)" == 303 ]] || exit 0
      count_file=/run/portainer-setup/retries
      count="$(cat "$count_file" 2>/dev/null || echo 0)"
      if (( count >= 6 )); then
        echo "portainer-setup-retry: setup still locked after 6 restarts; restart ${container} by hand" >&2
        exit 0
      fi
      echo $((count + 1)) > "$count_file"
      echo "portainer-setup-retry: setup locked with no admin; restart $((count + 1)) of 6"
      systemctl restart ${container}.service
    '';
  };
in
{
  options.my.infra.portainer = {
    enable = lib.mkEnableOption "Portainer, the container dashboard";

    port = lib.mkOption {
      type = lib.types.port;
      default = 9000;
      description = "Portainer's HTTP port on 127.0.0.1. Tailscale Serve adds HTTPS in front.";
    };

    tailnetPort = lib.mkOption {
      type = lib.types.port;
      default = 9443;
      description = "HTTPS port on the tailnet (modules/network/tailscale.nix).";
    };

    ntfyTopic = lib.mkOption {
      type = lib.types.str;
      default = "deploy";
      description = "ntfy topic that gets the first-admin setup code.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.services.podman.enable;
        message = "infra/portainer runs in Podman; enable services/podman too";
      }
      {
        assertion = config.my.services.ntfy.enable;
        message = "infra/portainer sends its setup code through ntfy; enable services/ntfy too";
      }
    ];

    virtualisation.oci-containers.containers.portainer = {
      image = "docker.io/portainer/portainer-ce:2.45.4@sha256:18616fff2998f8ca0e8ebe7f028658ae1682859cf43f212f81a849c1093ad639";
      # Only the HTTP port, on loopback. 9443 (its own self-signed HTTPS) and
      # 8000 (Edge agents) are not published.
      ports = [ "127.0.0.1:${toString cfg.port}:9000" ];
      volumes = [
        "/run/podman/podman.sock:/var/run/docker.sock"
        "/var/lib/portainer:/data"
      ];
      privileged = true;
      # Behind Tailscale Serve the browser's origin is the tailnet URL.
      cmd = [
        "--trusted-origins"
        url
      ];
    };

    systemd = {
      tmpfiles.rules = [ "d /var/lib/portainer 0700 root root -" ];

      services = {
        ${container} = {
          requires = [ "podman.socket" ];
          after = [ "podman.socket" ];
        };

        portainer-setup-code = {
          description = "Send Portainer's first-admin setup code to ntfy";
          wantedBy = [ "${container}.service" ];
          after = [
            "${container}.service"
            "ntfy-sh.service"
          ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = lib.getExe setupCode;
          };
        };

        portainer-setup-retry = {
          description = "Restart Portainer if first-admin setup timed out";
          serviceConfig = {
            Type = "oneshot";
            RuntimeDirectory = "portainer-setup";
            RuntimeDirectoryPreserve = true;
            ExecStart = lib.getExe setupRetry;
          };
        };
      };
      timers.portainer-setup-retry = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "10min";
          OnUnitActiveSec = "10min";
        };
      };
    };
  };
}
