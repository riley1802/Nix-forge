# Cassini knowledge models: Harrier embeddings and Qwen3 reranker on the CPU.
# llama-server on 127.0.0.1:8086 and :8110, tailnet HTTPS on the same ports.
# Riley asked for these on Dec 17, 2026 (Cassini job 5, step 1). Not Spark and
# not the retired GPU llama.cpp chat servers on 8081–8082, 8084–8085, 8087–8088.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.cassini.cassini-knowledge;
  hp = config.my.monitoring.homepage.link;
  stateDir = "/var/lib/cassini-knowledge";
  harrierPort = 8086;
  rerankerPort = 8110;
  llama = lib.getExe pkgs.llama-cpp-cpu;

  harrierModel = pkgs.fetchurl {
    name = "harrier-oss-v1-0.6B-Q8_0.gguf";
    url = "https://huggingface.co/SuperPauly/harrier-oss-v1-0.6b-gguf/resolve/main/harrier-oss-v1-0.6B-Q8_0.gguf";
    hash = "sha256-+XCSvXP2gUuLEXDKhVBxvEaLX6LPYabefh0sSopqULA=";
  };
  # LFS oid: f97092bd73f6814b8b1170ca855071bc468b5fa2cf61a6de7e1d2c4a8a6a50b0

  rerankerModel = pkgs.fetchurl {
    name = "qwen3-reranker-0.6b-q8_0.gguf";
    url = "https://huggingface.co/ggml-org/Qwen3-Reranker-0.6B-Q8_0-GGUF/resolve/main/qwen3-reranker-0.6b-q8_0.gguf";
    hash = "sha256-IsmXnOT7zcWs3DEMZkHDJ5fv8aqYC496Lbio6iNCmkg=";
  };
  # LFS oid: 22c9979ce4fbcdc5acdc310c6641c32797eff1aa980b8f7a2db8a8ea23429a48

  commonEnv = {
    CUDA_VISIBLE_DEVICES = "";
    LLAMA_CACHE = "${stateDir}/cache";
  };

  harrierArgs = [
    llama
    "--host"
    "127.0.0.1"
    "--port"
    (toString harrierPort)
    "--embeddings"
    "--pooling"
    "last"
    "-ngl"
    "0"
    "-c"
    "8192"
    "-np"
    "1"
    "--threads"
    "8"
    "--alias"
    "harrier-oss-v1-0.6b"
    "-m"
    harrierModel
  ];

  rerankerArgs = [
    llama
    "--host"
    "127.0.0.1"
    "--port"
    (toString rerankerPort)
    "--reranking"
    "--pooling"
    "rank"
    "-ngl"
    "0"
    "-c"
    "8192"
    "-np"
    "1"
    "--threads"
    "8"
    "--alias"
    "qwen3-reranker-0.6b"
    "-m"
    rerankerModel
  ];
in
{
  options.my.cassini.cassini-knowledge.enable =
    lib.mkEnableOption "Cassini Harrier embeddings and Qwen3 reranker (CPU llama.cpp)";

  config = lib.mkMerge [
    {
      # Harrier embeddings and Qwen3 reranker, CPU only. Declared even when off, so network/tailscale turns the
      # route off (tailscaled keeps a route until it is turned off).
      my.network.tailscale.routes = lib.mkOrder 600 [
        {
          port = 8086;
          on = cfg.enable;
        }
        {
          port = 8110;
          on = cfg.enable;
        }
      ];
    }
    (lib.mkIf cfg.enable {
      # Homepage card (monitoring/homepage); the number keeps its place on the page.
      my.monitoring.homepage.cards.AI = lib.mkOrder 530 [
        (hp.card "Harrier embeddings" {
          icon = hp.icon "magnify";
          href = hp.serve 8086;
          description = "Meaning search embeddings for Cassini";
          siteMonitor = hp.local 8086 "/health";
        })
        (hp.card "Qwen3 reranker" {
          icon = hp.icon "text-search";
          href = hp.serve 8110;
          description = "Re-ranks Cassini search hits";
          siteMonitor = hp.local 8110 "/health";
        })
      ];

      # Phone alert when one of these stops answering (monitoring/whats-running).
      my.monitoring.whats-running.checks = {
        "Harrier embeddings" = {
          url = "http://127.0.0.1:8086/health";
          unit = "cassini-harrier.service";
        };
        "Qwen3 reranker" = {
          url = "http://127.0.0.1:8110/health";
          unit = "cassini-reranker.service";
        };
      };

      users.users.cassini-knowledge = {
        isSystemUser = true;
        group = "cassini-knowledge";
        home = stateDir;
        createHome = true;
      };
      users.groups.cassini-knowledge = { };

      # One systemd attr: statix rejects assigning systemd more than twice.
      systemd = {
        tmpfiles.rules = [
          "d ${stateDir}/cache 0755 cassini-knowledge cassini-knowledge -"
        ];
        services.cassini-harrier = {
          description = "Harrier OSS embeddings for Cassini (CPU llama.cpp)";
          after = [ "network.target" ];
          wantedBy = [ "multi-user.target" ];
          environment = commonEnv;
          serviceConfig = {
            User = "cassini-knowledge";
            Group = "cassini-knowledge";
            WorkingDirectory = stateDir;
            ExecStart = lib.escapeShellArgs harrierArgs;
            Restart = "on-failure";
            RestartSec = 5;
            MemoryMax = "6G";
          };
        };
        services.cassini-reranker = {
          description = "Qwen3 reranker for Cassini (CPU llama.cpp)";
          after = [ "network.target" ];
          wantedBy = [ "multi-user.target" ];
          environment = commonEnv;
          serviceConfig = {
            User = "cassini-knowledge";
            Group = "cassini-knowledge";
            WorkingDirectory = stateDir;
            ExecStart = lib.escapeShellArgs rerankerArgs;
            Restart = "on-failure";
            RestartSec = 5;
            MemoryMax = "4G";
          };
        };
      };

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
        harrierPort # Harrier embeddings (Tailscale Serve)
        rerankerPort # Qwen3 reranker (Tailscale Serve)
      ];
    })
  ];
}
