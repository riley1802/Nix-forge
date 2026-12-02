# Cassini hub: the one service the Cassini app talks to (plan item 2,
# /mnt/project-files/plans/jarvis-vision.md). Section 1 of the build:
# typed chat from the app to the router and Flint, with Flint's real loading
# stages and the "Queued, you're next" stage, and the per-chat switch
# Auto / Fast / Smart / Flint (Auto is the default; the router picks).
#
# Files (this directory):
#   hub/         the service: FastAPI, async, one WebSocket per app (app.py),
#                Flint on Minty with observed stages and a queue (flint.py),
#                the "jarvis" database and its numbered schema steps (db.py)
#   PROTOCOL.md  every WebSocket message, for the app
#   tests/       run by `nix flake check` (checks.jarvis-hub in flake.nix):
#                a throwaway Postgres, a fake Flint and a fake router
#
# Listens on 127.0.0.1:8093 only. Nothing else can reach it until sign-in
# exists; the tailnet route comes with sign-in, in its own change.
#
# Database: a "jarvis" database in the desktop's existing Postgres, the one
# Immich uses (Riley's pick, Dec 1 2026, on the condition that it causes no
# harm). The hub signs in over the local socket as the "jarvis" system user
# (peer auth); the database and role are made by postgresql-setup.
# Any change to this module's ensureDatabases or ensureUsers restarts
# Postgres, and Immich with it, for a few seconds: postgresql.service is
# partOf postgresql.target, which requires postgresql-setup, so restarting
# postgresql-setup stops and starts the whole target (seen on the first
# deploy, Dec 2 2026, 00:40 Central). Say so before merging such a change.
#
# Flint: llama-server on Minty (flintUrl), reached over Tailscale. The hub
# never starts or stops it: Minty's llama-server unloads Flint after 20 idle
# minutes by itself (--sleep-idle-seconds) and a chat wakes it.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.jarvis-hub;
  port = 8093;

  python = pkgs.python3.withPackages (ps: [
    ps.asyncpg
    ps.fastapi
    ps.httpx
    ps.uvicorn
    ps.websockets
  ]);
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./main.py
      ./hub
    ];
  };
in
{
  options.my.services.jarvis-hub = {
    enable = lib.mkEnableOption "the Cassini hub (chat from the app to the router and Flint)";
    flintUrl = lib.mkOption {
      type = lib.types.str;
      default = "";
      example = "http://100.x.y.z:8080";
      description = ''
        Flint's llama-server on Minty, over Tailscale. Empty: the hub runs
        and says Flint isn't set up yet.
      '';
    };
    flintKeyFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "File holding the API key of Flint's llama-server (an agenix secret).";
    };
    autoPhoneModel = lib.mkOption {
      type = lib.types.enum [
        "fast"
        "smart"
      ];
      default = "fast";
      description = "The phone model that answers when Auto's router picks the phone.";
    };
  };

  config = lib.mkIf cfg.enable {
    users.users.jarvis = {
      isSystemUser = true;
      group = "jarvis";
    };
    users.groups.jarvis = { };

    # Same server as Immich; only a database and a role are added.
    services.postgresql = {
      enable = true;
      ensureDatabases = [ "jarvis" ];
      ensureUsers = [
        {
          name = "jarvis";
          ensureDBOwnership = true;
        }
      ];
    };

    systemd.services.jarvis-hub = {
      description = "Cassini hub on 127.0.0.1:${toString port}";
      after = [
        "network-online.target"
        "postgresql-setup.service"
      ];
      wants = [ "network-online.target" ];
      requires = [ "postgresql-setup.service" ];
      wantedBy = [ "multi-user.target" ];
      environment = {
        JARVIS_DB_DSN = "postgresql:///jarvis?host=/run/postgresql";
        JARVIS_ROUTER_URL = "http://127.0.0.1:8091";
        JARVIS_FLINT_URL = cfg.flintUrl;
        JARVIS_AUTO_PHONE_MODEL = cfg.autoPhoneModel;
      }
      // lib.optionalAttrs (cfg.flintKeyFile != null) {
        JARVIS_FLINT_KEY_FILE = "%d/flint-key";
      };
      serviceConfig = {
        ExecStart = "${python}/bin/python3 -I ${src}/main.py --host 127.0.0.1 --port ${toString port}";
        User = "jarvis";
        Group = "jarvis";
        Restart = "always";
        RestartSec = 2;
        LoadCredential = lib.optional (cfg.flintKeyFile != null) "flint-key:${cfg.flintKeyFile}";
        MemoryMax = "1G";
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        NoNewPrivileges = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        RestrictNamespaces = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
        # Loopback (the router, the app's local tests) and the tailnet
        # (Flint on Minty), nothing else.
        IPAddressAllow = [
          "localhost"
          "100.64.0.0/10"
          "fd7a:115c:a1e0::/48"
        ];
        IPAddressDeny = "any";
      };
    };
  };
}
