# Cassini hub: the one service the Cassini app talks to (plan item 2,
# /mnt/project-files/plans/jarvis-vision.md). Section 1 of the build:
# typed chat from the app to the models on Minty, with real loading stages and
# the "Queued, you're next" stage, and the per-chat switch Auto / Fast /
# Smart / Flint.
#
# The code lives in the Cassini repo (backend/hub), and only there (Riley's
# pick, Dec 15 2026; Cassini is public so nothing needs a token to fetch it).
# This module fetches it at the commit pinned below (`source`): a hub change
# is a Cassini PR, then a Nix-forge PR that moves the pin. checks.cassini-hub
# runs Cassini's hub tests at that same commit.
#
# Models: PolyStrata on Minty (port 8090, over the tailnet), one model loaded
# at a time. Each chat mode names its model (modeModels; Riley's picks, Dec 15
# 2026: Auto and Fast Qwen3.6, Smart Qwen4, Flint Flint), and a mode whose
# model isn't loaded shows Loading model while PolyStrata switches. The hub
# has its own PolyStrata key (secrets/cassini-hub-polystrata.age).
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
# Database: a "cassini" database in the desktop's existing Postgres, the one
# Immich uses (Riley's pick, Dec 1 2026, on the condition that it causes no
# harm). The hub signs in over the local socket as the "cassini" system user
# (peer auth); the database and role are made by postgresql-setup. Until the
# Dec 2026 restructure they were called "jarvis"; cassini/cassini-move moved
# them once, on the deploy that renamed them.
# Any change to this module's ensureDatabases or ensureUsers restarts
# Postgres, and Immich with it, for a few seconds: postgresql.service is
# partOf postgresql.target, which requires postgresql-setup, so restarting
# postgresql-setup stops and starts the whole target (seen on the first
# deploy, Dec 2 2026, 00:40 Central). Say so before merging such a change.
#
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.cassini.cassini-hub;
  hp = config.my.monitoring.homepage.link;
  port = 8093;
  assetlinksPort = cfg.passkey.filePort;
  passkeysOn = cfg.passkey.rpId != "" && cfg.passkey.appCertSha256 != [ ];
  # The desktop's timers that the app's Schedule shows as automatic runs
  # (Riley's picks, Dec 16 2026). Each time comes from the timer itself, so
  # a changed OnCalendar shows up without touching this list. A unit that
  # isn't on this host (its service is off) is left out.
  scheduleTimerUnits = [
    {
      unit = "backup-vaultwarden";
      label = "Vaultwarden backup";
    }
    {
      unit = "n8n-export";
      label = "n8n export";
    }
    {
      unit = "message-router-train";
      label = "Router training";
    }
    {
      unit = "lidarr-drive";
      label = "Lidarr to drive";
    }
    {
      unit = "nix-gc";
      label = "Nix garbage collection";
    }
    {
      unit = "rust-server-wipe-restart";
      label = "Rust wipe restart";
    }
  ];
  scheduleTimers = lib.concatMap (
    t:
    let
      timer = config.systemd.timers.${t.unit} or null;
      spec = if timer == null then null else (timer.timerConfig.OnCalendar or null);
    in
    lib.optional (spec != null) {
      inherit (t) unit label;
      on_calendar = spec;
    }
  ) scheduleTimerUnits;

  python = pkgs.python3.withPackages (ps: [
    ps.asyncpg
    ps.fastapi
    ps.httpx
    ps.uvicorn
    ps.webauthn
    ps.websockets
  ]);
  # Cassini's hub, at the commit this pins (see the top of this file).
  cassini = pkgs.fetchFromGitHub {
    owner = "riley1802";
    repo = "Cassini";
    # Cassini main at the merge of PR #60 (Dec 21 2026): the hub reads its settings as
    # CASSINI_*, with the old JARVIS_* names as a fallback until a later PR drops them.
    # The pin before this (0f0cf7e) was the merge of PR #57 (card topic matching).
    rev = "3c97e8cd302b9005c6b0e704b7b806b7a3493fe2";
    hash = "sha256-Eehcoo4+dkSmMbTI5KaJMp/1+87T8hxe/bf4UTUMdBE=";
  };
  src = "${cassini}/backend/hub";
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
  options.my.cassini.cassini-hub = {
    enable = lib.mkEnableOption "the Cassini hub (chat from the app to the models on Minty)";
    source = lib.mkOption {
      type = lib.types.str;
      default = src;
      readOnly = true;
      description = "The hub's code: Cassini's backend/hub at the pinned commit (checks.cassini-hub tests it).";
    };
    polystrataUrl = lib.mkOption {
      type = lib.types.str;
      default = "https://rileys-minty.taile9f484.ts.net:8090";
      description = "PolyStrata on Minty, over the tailnet (Tailscale Serve's HTTPS on 8090).";
    };
    polystrataKeyFile = lib.mkOption {
      type = lib.types.path;
      default = config.age.secrets.cassini-hub-polystrata.path;
      defaultText = lib.literalExpression "config.age.secrets.cassini-hub-polystrata.path";
      description = "The hub's own PolyStrata key (secrets/cassini-hub-polystrata.age).";
    };
    freshrssUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://127.0.0.1:8095/api/greader.php";
      description = "FreshRSS Google Reader API on this desktop (loopback).";
    };
    freshrssUser = lib.mkOption {
      type = lib.types.str;
      default = "admin";
      description = "FreshRSS user the hub signs in as.";
    };
    freshrssPasswordFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default =
        if builtins.pathExists ../../../secrets/freshrss-api-password.age then
          config.age.secrets.freshrss-api-password.path
        else
          null;
      defaultText = lib.literalExpression "config.age.secrets.freshrss-api-password.path when secrets/freshrss-api-password.age exists";
      description = "File holding the FreshRSS API password (an agenix secret). Null until Riley creates the secret.";
    };
    modeModels = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      # Riley's picks, Dec 15 2026. A mode left out keeps its old way: the
      # phone for Fast and Smart, the router for Auto.
      default = {
        auto = "qwen3.6-35b-a3b-ud-q3_k_m";
        fast = "qwen3.6-35b-a3b-ud-q3_k_m";
        smart = "qwen4-35b-a3b-ista-iq3xxs-q8t";
        flint = "flint-40b-a2.5b-ud-q3_k_xl";
      };
      description = "The PolyStrata model that answers each chat mode (auto, fast, smart, flint).";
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
        # Not 8094: on Dec 2 2026 nixctl-bridge (removed Dec 2026) shared it
        # and ended up on Funnel; tailscale-funnel now checks this port serves
        # the file.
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

  config = lib.mkMerge [
    {
      # Cassini hub: tailnet only, sign-in required. Declared even when off, so network/tailscale turns the
      # route off (tailscaled keeps a route until it is turned off).
      my.network.tailscale.routes = lib.mkOrder 570 [
        {
          port = 8443;
          target = 8093;
          on = cfg.enable;
        }
      ];
    }
    (lib.mkIf cfg.enable {
      # Homepage card (monitoring/homepage); the number keeps its place on the page.
      my.monitoring.homepage.cards.Infra = lib.mkOrder 570 [
        (hp.card "Cassini hub" {
          icon = hp.icon "cellphone-link";
          href = hp.serve 8443;
          description = "Cassini app backend";
          siteMonitor = hp.local 8093 "/v1/health";
        })
      ];

      # Phone alert when this stops answering (monitoring/whats-running).
      my.monitoring.whats-running.checks."Cassini hub" = {
        url = "http://127.0.0.1:8093/v1/health";
        unit = "cassini-hub.service";
      };

      # The hub's own PolyStrata key (Riley's pick, Dec 15 2026); root-only,
      # handed to the hub as a credential.
      age.secrets.cassini-hub-polystrata = {
        file = ../../../secrets/cassini-hub-polystrata.age;
        mode = "0400";
        owner = "root";
        group = "root";
      };

      # FreshRSS API password for Cards and feed tools. Off until Riley
      # creates secrets/freshrss-api-password.age; the hub then reports
      # "FreshRSS not set up" and writes no cards.
      age.secrets.freshrss-api-password =
        lib.mkIf (builtins.pathExists ../../../secrets/freshrss-api-password.age)
          {
            file = ../../../secrets/freshrss-api-password.age;
            mode = "0400";
            owner = "root";
            group = "root";
          };

      # The same uid and gid the "jarvis" user and group had, so nothing the
      # old user owned needs a new owner after the rename (Dec 2026).
      users.users.cassini = {
        isSystemUser = true;
        uid = 970;
        group = "cassini";
      };
      users.groups.cassini.gid = 965;

      # Same server as Immich; only a database and a role are added.
      services.postgresql = {
        enable = true;
        ensureDatabases = [ "cassini" ];
        ensureUsers = [
          {
            name = "cassini";
            ensureDBOwnership = true;
          }
        ];
      };

      systemd.services.cassini-hub = {
        description = "Cassini hub on 127.0.0.1:${toString port}";
        # The voice is wanted, not required: the hub still starts if it is
        # down, and a voice turn then tells the phone why.
        after = [
          "network-online.target"
          "postgresql-setup.service"
          "cassini-voice.service"
        ];
        wants = [
          "network-online.target"
          "cassini-voice.service"
        ];
        requires = [ "postgresql-setup.service" ];
        wantedBy = [ "multi-user.target" ];
        environment = {
          CASSINI_DB_DSN = "postgresql:///cassini?host=/run/postgresql";
          CASSINI_ROUTER_URL = "http://127.0.0.1:8091";
          # The hub's model client is still called Flint in its code; it now
          # talks to PolyStrata, which serves every model.
          CASSINI_FLINT_URL = cfg.polystrataUrl;
          CASSINI_FLINT_KEY_FILE = "%d/polystrata-key";
          CASSINI_MODE_MODELS = lib.concatStringsSep "," (
            lib.mapAttrsToList (mode: model: "${mode}=${model}") cfg.modeModels
          );
          CASSINI_AUTO_PHONE_MODEL = cfg.autoPhoneModel;
          # Tap to talk. The app turns speech into text on the phone (voice.text). Nothing
          # listens on 8089 any more (the desktop's Nemotron was removed Dec 21 2026); apps
          # that still stream audio (0.5.1 and older) get stt_down.
          # Chatterbox on 8092 speaks the reply.
          CASSINI_STT_URL = "http://127.0.0.1:8089";
          CASSINI_TTS_URL = "http://127.0.0.1:8092";
          # Schedule: which desktop timers to show, and when each next fires.
          CASSINI_SCHEDULE_TIMERS = builtins.toJSON scheduleTimers;
          CASSINI_SYSTEMD_ANALYZE = "${config.systemd.package}/bin/systemd-analyze";
          CASSINI_FRESHRSS_URL = cfg.freshrssUrl;
          CASSINI_FRESHRSS_USER = cfg.freshrssUser;
        }
        // lib.optionalAttrs passkeysOn {
          CASSINI_RP_ID = cfg.passkey.rpId;
          CASSINI_APP_CERTS = lib.concatStringsSep "," cfg.passkey.appCertSha256;
        }
        // lib.optionalAttrs (cfg.freshrssPasswordFile != null) {
          CASSINI_FRESHRSS_PASSWORD_FILE = "%d/freshrss-api-password";
        };
        serviceConfig = {
          ExecStart = "${python}/bin/python3 -I ${src}/main.py --host 127.0.0.1 --port ${toString port}";
          User = "cassini";
          Group = "cassini";
          Restart = "always";
          RestartSec = 2;
          LoadCredential = [
            "polystrata-key:${cfg.polystrataKeyFile}"
          ]
          ++ lib.optional (
            cfg.freshrssPasswordFile != null
          ) "freshrss-api-password:${cfg.freshrssPasswordFile}";
          MemoryMax = "1G";
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
            "AF_UNIX"
          ];
          # Loopback (the router, the app's local tests) and the tailnet
          # (PolyStrata on Minty), nothing else.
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
    })
  ];
}
