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
#                and sign-in: passkey or 4-digit PIN, 15-minute lockout after
#                10 wrong tries (auth.py)
#   assetlinks.py  the one public file (see Passkeys below)
#   PROTOCOL.md  every WebSocket message, for the app
#   tests/       run by `nix flake check` (checks.jarvis-hub in flake.nix):
#                a throwaway Postgres, a fake Flint, a fake router and a
#                software passkey
#
# Listens on 127.0.0.1:8093. The app reaches it over the tailnet only, at
# https://<this machine's tailnet name>:8443, through Tailscale Serve
# (modules/network/tailscale.nix). Every connection signs in first.
#
# Passkeys: Android lets the app use a passkey for the tailnet name only if
# Google's servers can fetch https://<that name>/.well-known/assetlinks.json
# naming the app and its signing key. So that one file, and nothing else, is
# public: assetlinks.py on 127.0.0.1:8097, published on 443 by Tailscale
# Funnel (Riley's pick, Dec 2 2026). Both stay off until passkey.appCertSha256
# holds the app's signing key; until then only the PIN works.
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
  assetlinksPort = cfg.passkey.filePort;
  passkeysOn = cfg.passkey.rpId != "" && cfg.passkey.appCertSha256 != [ ];

  python = pkgs.python3.withPackages (ps: [
    ps.asyncpg
    ps.fastapi
    ps.httpx
    ps.uvicorn
    ps.webauthn
    ps.websockets
  ]);
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./main.py
      ./assetlinks.py
      ./hub
    ];
  };
  hardening = {
    ProtectSystem = "strict";
    ProtectHome = true;
    PrivateTmp = true;
    PrivateDevices = true;
    NoNewPrivileges = true;
    ProtectKernelTunables = true;
    ProtectKernelModules = true;
    ProtectControlGroups = true;
    RestrictNamespaces = true;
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
    passkey = {
      rpId = lib.mkOption {
        type = lib.types.str;
        default = "";
        example = "nixos.taile9f484.ts.net";
        description = ''
          The passkeys' relying party: this machine's tailnet name. Changing it
          later breaks every passkey made under the old one.
        '';
      };
      appId = lib.mkOption {
        type = lib.types.str;
        # Riley's pick, Dec 2 2026. Fixed once passkeys point at it: a new id
        # is a new app on the phone and breaks its passkeys.
        default = "dev.riley.cassini";
        description = "The app's Android package name, as in its build.gradle applicationId.";
      };
      filePort = lib.mkOption {
        type = lib.types.port;
        # 8094 is nixctl-bridge's. Sharing it put the bridge on Funnel on
        # Dec 2 2026; tailscale-funnel now checks this port serves the file.
        default = 8097;
        readOnly = true;
        description = "Loopback port of the passkey file (assetlinks.py); Tailscale Funnel publishes it on 443.";
      };
      appCertSha256 = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "AB:CD:...:EF" ];
        description = ''
          SHA-256 fingerprints of the certificates the app is signed with (as
          keytool or Gradle's signingReport prints them). Empty: passkeys are
          off, the public file and Funnel are off, and only the PIN works.
        '';
      };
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
      // lib.optionalAttrs passkeysOn {
        JARVIS_RP_ID = cfg.passkey.rpId;
        JARVIS_APP_CERTS = lib.concatStringsSep "," cfg.passkey.appCertSha256;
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
      }
      // hardening;
    };

    # The public file for passkeys. Loopback only; Tailscale Funnel is what
    # makes it public (modules/network/tailscale.nix, tailscale-funnel).
    systemd.services.cassini-assetlinks = lib.mkIf passkeysOn {
      description = "Cassini's passkey file (assetlinks.json) on 127.0.0.1:${toString assetlinksPort}";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        ExecStart = lib.escapeShellArgs (
          [
            "${pkgs.python3}/bin/python3"
            "-I"
            "${src}/assetlinks.py"
            "--port"
            (toString assetlinksPort)
            "--package"
            cfg.passkey.appId
          ]
          ++ lib.concatMap (c: [
            "--cert"
            c
          ]) cfg.passkey.appCertSha256
        );
        DynamicUser = true;
        Restart = "always";
        RestartSec = 2;
        MemoryMax = "64M";
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
        ];
        IPAddressAllow = "localhost";
        IPAddressDeny = "any";
      }
      // hardening;
    };
  };
}
