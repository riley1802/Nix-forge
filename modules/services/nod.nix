# Nod: n8n Labs' open-source personal agent (research preview), self-hosted
# as a trial. Its draw is that it builds, tests and fixes n8n workflows in
# place through n8n's instance-level MCP server, and it can run on a local
# model when Claude's usage runs out.
# Riley's picks, Dec 4-5, one topic at a time:
# - Install: the self-hosted server, not the Flatpak desktop app. Tailnet
#   only: HTTPS on 4310 through Tailscale Serve (modules/network/tailscale.nix);
#   the server port is published on 127.0.0.1 only.
# - Usage analytics to n8n: off, and the feedback collector and onboarding
#   email signup off too. Nothing goes to n8n's PostHog.
# - Safety check ("trust check", NOD_TRUST_MODEL): the selected model, which
#   is Qwen4 on Minty. Nothing goes to a cloud checker.
#
# How it runs: Nod ships a Docker Compose stack (server, Postgres 17, a
# Docker API proxy, a Chromium browser, a command workspace and its
# firewall). This unit runs that upstream compose file, pinned to one Nod
# commit, with docker-compose against Podman's Docker-compatible socket
# (services/podman.nix). The first start builds Nod's three images on this
# computer, so Nod's page answers only after that build (tens of minutes
# and several GB of downloads; `nixctl logs nod-server` shows progress).
# Nod does not test Podman, and its setup script wants Docker API 1.44 or
# newer, which Podman's compat API does not report. So this module writes
# Nod's .env itself and skips that script; the rest is still untested here.
#
# Secrets: the first start makes the server token, the vault key and the
# Postgres password (the same way Nod's setup.sh does) in
# /var/lib/nod-server/secrets.env, root only, and never changes them after.
# The token opens Nod in the browser: run `nod-token` on the desktop. The
# vault key encrypts the sign-ins Nod stores, so losing that file loses them.
#
# Model: an OpenAI-compatible server (model.url). The API key is read from
# model.keyFile at each start; with none, Nod starts and shows the model
# connection as needing attention.
#
# n8n: connected in Nod's own page (Apps, n8n), with the token from n8n's
# Settings, Instance-level MCP. Inside Nod's container, localhost is the
# container, so the address to enter is the tailnet one.
#
# Remove: set my.services.nod.enable = false. The stack stops and its
# containers go; the data stays in Podman volumes nod_* and in
# /var/lib/nod-server until they are deleted by hand.
# https://github.com/n8n-io/nod/blob/f22e0b6a3dda3b95f3414c1ccfeb4ab6f0ee206f/deployment/self-host/compose.yaml
# https://github.com/n8n-io/nod/blob/f22e0b6a3dda3b95f3414c1ccfeb4ab6f0ee206f/docs/src/content/docs/deploy/configuration.md
# https://github.com/n8n-io/nod/blob/f22e0b6a3dda3b95f3414c1ccfeb4ab6f0ee206f/docs/src/content/docs/deploy/analytics.md
# https://github.com/n8n-io/nod/blob/f22e0b6a3dda3b95f3414c1ccfeb4ab6f0ee206f/docs/src/content/docs/connect/local-models.mdx
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.nod;

  rev = "f22e0b6a3dda3b95f3414c1ccfeb4ab6f0ee206f"; # main, Dec 4 2026
  src = pkgs.fetchFromGitHub {
    owner = "n8n-io";
    repo = "nod";
    inherit rev;
    hash = "sha256-bxIRaT4nv6pQFfzg+d9C54HY9hP6MowNLgvk5UAlfpM=";
  };
  composeFile = "${src}/deployment/self-host/compose.yaml";

  # Podman rejects the uid=/gid= tmpfs options in Nod's compose file
  # ("unknown mount option uid=1000"; the browser failed on Dec 5). Its own
  # option U sets a tmpfs mount's owner to the container's user, which is
  # node (1000) in both images, so the result is the same.
  # https://github.com/containers/podman/blob/v5.8.6/libpod/container_internal_common.go
  composeOverride = pkgs.writeText "nod-podman.yaml" ''
    services:
      server:
        tmpfs: !override
          - /tmp:mode=1777,size=256m,U
      browser:
        tmpfs: !override
          - /tmp:size=512m
          - /home/node:mode=700,size=256m,U
  '';

  stateDir = "/var/lib/nod-server";
  secretsFile = "${stateDir}/secrets.env";
  envFile = "${stateDir}/nod.env";

  # Everything here but the model key is not secret. Read by docker-compose
  # for the compose file's ${...} values and by the server container.
  settings = {
    COMPOSE_PROJECT_NAME = "nod";
    # A new commit gets new image tags, so a pin change builds fresh images.
    NOD_IMAGE_TAG = builtins.substring 0 12 rev;
    PORT = toString cfg.port;
    NOD_BIND_ADDRESS = "127.0.0.1";
    NOD_PUBLIC_URL = "https://${config.my.tailnetHost}:${toString cfg.port}";
    NOD_ANALYTICS_ENABLED = "false";
    NOD_FEEDBACK_ENABLED = "false";
    NOD_ONBOARDING_EMAIL_URL = "";
    NOD_TRUST_MODEL = "selected";
    NOD_SERVER_MEMORY = "2g";
    NOD_BROWSER_MEMORY = "3g";
    NOD_WORKSPACE_MEMORY = "2g";
  }
  // lib.optionalAttrs (cfg.model.url != "") {
    LLM_PROVIDER = "compatible";
    OPENAI_COMPATIBLE_BASE_URL = cfg.model.url;
  }
  // lib.optionalAttrs (cfg.model.name != "") { LLM_MODEL = cfg.model.name; };
  settingsFile = pkgs.writeText "nod-settings.env" (
    lib.concatStrings (lib.mapAttrsToList (k: v: "${k}=${v}\n") settings)
  );

  compose = "${pkgs.docker-compose}/bin/docker-compose --project-name nod --file ${composeFile} --file ${composeOverride} --env-file ${envFile}";

  nodToken = pkgs.writeShellScriptBin "nod-token" ''
    # Prints the token that opens Nod's page (asks for your password).
    exec /run/wrappers/bin/pkexec ${pkgs.gnused}/bin/sed -n 's/^NOD_AUTH_TOKEN=//p' ${secretsFile}
  '';
in
{
  options.my.services.nod = {
    enable = lib.mkEnableOption "Nod, n8n Labs' personal agent (self-hosted server, tailnet only)";
    port = lib.mkOption {
      type = lib.types.port;
      default = 4310;
      description = "Port on 127.0.0.1 and on the tailnet (HTTPS through Tailscale Serve).";
    };
    model = {
      url = lib.mkOption {
        type = lib.types.str;
        default = "";
        example = "http://rileys-minty.taile9f484.ts.net:8080/v1";
        description = ''
          OpenAI-compatible model server, reachable from Nod's container.
          Empty: Nod starts with no model and one is added in its page.
        '';
      };
      name = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = "Model id on that server. Empty: Nod picks from the server's list.";
      };
      keyFile = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = "File holding that server's API key (an agenix secret).";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.services.podman.enable;
        message = "services/nod needs services/podman (its Docker-compatible socket)";
      }
      {
        assertion = config.my.network.tailscale.enable;
        message = "services/nod needs network/tailscale (it is reached through Tailscale Serve)";
      }
    ];

    environment.systemPackages = [ nodToken ];

    systemd.services.nod-server = {
      description = "Nod (n8n Labs agent) on 127.0.0.1:${toString cfg.port}";
      wantedBy = [ "multi-user.target" ];
      requires = [ "podman.socket" ];
      after = [
        "podman.socket"
        "network-online.target"
      ];
      wants = [ "network-online.target" ];
      environment = {
        DOCKER_HOST = "unix:///run/docker.sock";
        # The server container's env_file.
        NOD_ENV_FILE = envFile;
        # Podman's compat API builds with the classic build endpoint.
        DOCKER_BUILDKIT = "0";
        COMPOSE_BAKE = "false";
      };
      preStart = ''
        set -eu
        umask 077
        if [ ! -s ${secretsFile} ]; then
          {
            printf 'NOD_AUTH_TOKEN=%s\n' "$(${pkgs.openssl}/bin/openssl rand -hex 32)"
            printf 'NOD_VAULT_KEY=%s\n' "$(${pkgs.openssl}/bin/openssl rand -base64 32)"
            printf 'NOD_POSTGRES_PASSWORD=%s\n' "$(${pkgs.openssl}/bin/openssl rand -hex 32)"
          } > ${secretsFile}.new
          mv ${secretsFile}.new ${secretsFile}
        fi
        {
          cat ${settingsFile} ${secretsFile}
          ${lib.optionalString (cfg.model.keyFile != null) ''
            printf 'OPENAI_COMPATIBLE_API_KEY=%s\n' "$(tr -d '\n' < ${cfg.model.keyFile})"
          ''}
        } > ${envFile}.new
        mv ${envFile}.new ${envFile}
      '';
      # Attached `up`: the unit is active at once (a deploy does not wait for
      # the first image build) and container logs go to the journal.
      script = "exec ${compose} up --build --remove-orphans";
      # Removes the containers and networks; the volumes (Nod's data) stay.
      postStop = "${compose} down || true";
      serviceConfig = {
        StateDirectory = "nod-server";
        StateDirectoryMode = "0700";
        Restart = "on-failure";
        RestartSec = 60;
        TimeoutStopSec = 180;
      };
    };
  };
}
