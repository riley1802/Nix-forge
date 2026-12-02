# Message router: decides, for every message Riley sends the voice
# assistant, whether the small model on his phone answers ("phone") or Flint
# on Minty is woken for it ("flint"). Riley picked a SetFit classifier for
# this over d1-2B (Dec 1 2026): a small sentence-embedding model fine-tuned
# on example messages, plus a logistic-regression head. CPU only; neither
# GPU is touched.
#
# Files (this directory):
#   examples.toml  every example message, [train] and a held-out [test].
#                  The one file to edit to teach it something.
#   router.py      training, scoring and the HTTP service.
#
# Service: 127.0.0.1:8091, loopback only.
#   POST /route     {"text": "..."} -> {"route": "phone"|"flint", "confidence", "ms", "model"}
#   POST /feedback  {"text": "...", "route": "phone"|"flint"}: a correction
#                   (the future thumbs-up/down toast). Lands in
#                   /var/lib/message-router/corrections.jsonl and is trained
#                   on at the next retrain; never used for scoring.
#   GET  /health    the running model and its held-out accuracy.
#
# Training: message-router-train, every night at 04:30 and after each
# deploy that changes the examples or the code. If nothing is new since the
# running model, it does nothing. Otherwise it trains a new model, scores it
# and the running model on [test], and swaps the new one in only if it
# scores at least as well. The service picks up the swap by itself.
# Results: /var/lib/message-router/last-train.json and
# models/<id>/metrics.json (accuracy, misses, timing).
#
# message-router-compare trains each model in compareModels once (per
# compareRun; the running model's own base is not trained again, its scores
# are reused) and writes their scores side by side to
# compare/<compareRun>/summary.json, so Riley can pick baseModel. It swaps
# nothing. .github/workflows/router-report.yml prints all of it.
#
# Weights come from Hugging Face on first use and are cached in
# /var/lib/message-router/hf. SetFit is packages/setfit.nix (not in nixpkgs).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.message-router;

  stateDir = "/var/lib/message-router";
  port = 8091;

  python = pkgs.python3.withPackages (ps: [
    ps.datasets
    ps.scikit-learn
    ps.sentence-transformers
    pkgs.setfit
  ]);
  router = "${python}/bin/python3 -I ${./router.py}";
  examples = ./examples.toml;

  # The base models compared once for Riley's pick (all 110M parameters or
  # fewer): SetFit's own default, and two smaller, faster ones.
  compareModels = [
    "sentence-transformers/paraphrase-mpnet-base-v2" # 109.5M
    "BAAI/bge-small-en-v1.5" # 33.4M
    "sentence-transformers/all-MiniLM-L6-v2" # 22.7M
  ];
  compareRun = "2026-12-01";

  environment = {
    HOME = stateDir;
    HF_HOME = "${stateDir}/hf";
    HF_HUB_DISABLE_TELEMETRY = "1";
    TQDM_DISABLE = "1";
    TOKENIZERS_PARALLELISM = "false";
    CUDA_VISIBLE_DEVICES = "";
  };

  hardening = {
    User = "message-router";
    Group = "message-router";
    StateDirectory = "message-router";
    # Readable by the GitHub runner, which prints the reports.
    StateDirectoryMode = "0755";
    UMask = "0022";
    WorkingDirectory = stateDir;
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
  };

  # Training runs only when nothing else wants the CPU.
  background = hardening // {
    Type = "oneshot";
    Nice = 19;
    CPUSchedulingPolicy = "idle";
    IOSchedulingClass = "idle";
    MemoryMax = "8G";
    TimeoutStartSec = "3h";
  };
in
{
  options.my.services.message-router = {
    enable = lib.mkEnableOption "the phone-or-Flint message router (SetFit, CPU)";
    baseModel = lib.mkOption {
      type = lib.types.str;
      default = "sentence-transformers/paraphrase-mpnet-base-v2";
      description = "Hugging Face sentence-transformers model the router is fine-tuned from.";
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        users.users.message-router = {
          isSystemUser = true;
          group = "message-router";
          home = stateDir;
        };
        users.groups.message-router = { };

        systemd.services.message-router = {
          description = "Phone-or-Flint message router on 127.0.0.1:${toString port}";
          after = [ "network.target" ];
          wantedBy = [ "multi-user.target" ];
          environment = environment // {
            HF_HUB_OFFLINE = "1";
          };
          serviceConfig = hardening // {
            ExecStart = "${router} serve --state ${stateDir} --port ${toString port} --threads 2";
            Restart = "on-failure";
            RestartSec = 5;
            MemoryMax = "2G";
            IPAddressAllow = "localhost";
            IPAddressDeny = "any";
          };
        };
      }
      {
        # Nightly retrain.
        systemd = {
          services.message-router-train = {
            description = "Retrain the message router; swap in only if no worse";
            after = [ "network-online.target" ];
            wants = [ "network-online.target" ];
            inherit environment;
            serviceConfig = background // {
              ExecStart = "${router} train --examples ${examples} --state ${stateDir} --base ${cfg.baseModel}";
            };
          };

          timers.message-router-train = {
            description = "Nightly message router retrain";
            wantedBy = [ "timers.target" ];
            timerConfig = {
              OnCalendar = "*-*-* 04:30:00";
              Persistent = true;
            };
          };
        };
      }
      {
        # One-off: trains each of compareModels once and records their scores.
        systemd.services.message-router-compare = {
          description = "Compare base models for the message router, run ${compareRun}";
          after = [
            "network-online.target"
            "message-router-train.service"
          ];
          wants = [ "network-online.target" ];
          unitConfig.ConditionPathExists = "!${stateDir}/compare/${compareRun}/summary.json";
          inherit environment;
          serviceConfig = background // {
            ExecStart = "${router} compare --examples ${examples} --state ${stateDir} --run ${compareRun} --base ${lib.concatStringsSep " " compareModels}";
          };
        };
      }
      {
        # Queues a retrain (and the comparison, once) after a deploy that changes
        # the examples, the code or the base model, so new examples do not wait
        # for the night. --no-block: the deploy does not wait for training.
        systemd.services.message-router-train-on-deploy = {
          description = "Queue a message router retrain after a deploy";
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          wantedBy = [ "multi-user.target" ];
          restartTriggers = [
            examples
            ./router.py
            cfg.baseModel
          ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${pkgs.systemd}/bin/systemctl start --no-block message-router-train.service message-router-compare.service";
          };
        };
      }
    ]
  );
}
