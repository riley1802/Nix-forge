# Liquid d1-2B, the decision model, always on the GTX 1660 SUPER. It answers
# typed questions about a state (yes/no, one of several choices, a score) in
# one forward pass, with no generated text. For the voice assistant it is the
# step that decides, for every message, whether Flint on Minty is needed or
# the phone's own model can answer.
#
# llama.cpp v0.8.0 (packages/llama-cpp-upstream.nix) on 127.0.0.1:8086,
# loopback only, no key yet. POST /v1/systemone, GET /health.
# https://huggingface.co/LiquidAI/d1-2B-GGUF
#
# packages/gpu-vram-guard runs it on the 1660 SUPER only, capped at capMiB.
# d1-bench measures it once after each deploy that changes it: how long a
# routing decision takes on a few realistic messages, and the VRAM used. The
# result goes to the journal and to GitHub as the commit status "bench/d1",
# with VRAM per card ("vram/cards") and per GPU program ("vram/programs").
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.services.d1;
  port = 8086;
  smi = "${lib.getBin config.hardware.nvidia.package}/bin/nvidia-smi";

  # GTX 1660 SUPER, from `nvidia-smi -L` on this machine (as services/spark).
  gpu = "GPU-f2ae9716-6783-f900-4fed-c05b9cb3a6aa";
  # The card drives no display, so the margins are small. Weights are
  # 1.85 GB; the rest is the batch buffer and the context.
  capMiB = 4608;
  reserveMiB = 512;
  floorMiB = 256;
  guardExit = 75;

  # Q8_0: the 8-bit file Liquid publishes next to BF16, the near-lossless
  # choice. Text only for now, so the picture encoder (mmproj) is not loaded.
  model = pkgs.fetchurl {
    name = "d1-2B-Q8_0.gguf";
    # Hash from the first CI fetch over HTTPS (Dec 1, 2026); 1,846,240,576 bytes.
    url = "https://huggingface.co/LiquidAI/d1-2B-GGUF/resolve/main/d1-2B-Q8_0.gguf";
    hash = "sha256-BzMT2StTsKyBk9tukGyzx4qYGD0kSxW3uPVCYRXGc4w=";
  };

  run = pkgs.writeShellScript "d1-run" ''
    exec ${lib.getExe pkgs.gpu-vram-guard} \
      --smi ${smi} --gpu ${gpu} --expect 1660 \
      --cap ${toString capMiB} --reserve ${toString reserveMiB} \
      --floor ${toString floorMiB} --label d1 \
      -- ${lib.getExe' pkgs.llama-cpp-upstream "llama-server"} \
      --host 127.0.0.1 --port ${toString port} \
      -m ${model} --alias d1-2B \
      -ngl 999 -np 1 \
      -c 8192 -b 8192 -ub 8192
  '';

  # A question is read in one batch, so -b and -ub (8192, Liquid's setting)
  # bound how long a state can be. The context matches.

  # The routing question, over three messages as the phone would mirror them.
  question = {
    route = {
      type = "choice";
      instructions = "Who should answer the user's latest message?";
      criteria = {
        phone = "A small model on the phone: chat, quick facts, short answers, simple reminders";
        flint = "A large model on the server: code, multi-step tasks, long documents, tools, research";
      };
    };
  };
  requests =
    lib.mapAttrs
      (
        name: state:
        pkgs.writeText "d1-bench-${name}.json" (
          builtins.toJSON {
            inherit state;
            questions = question;
          }
        )
      )
      {
        short = {
          messages = [
            {
              role = "user";
              content = "hey what time is it in tokyo";
            }
          ];
        };
        medium = {
          messages = [
            {
              role = "user";
              content = "Can you remind me tomorrow at 9 to email my professor about the essay extension?";
            }
          ];
        };
        long = {
          messages = [
            {
              role = "user";
              content = "My NixOS deploy failed again. Comin says the build of nemo-speech-cpp failed in the CUDA step, and the deploy report on GitHub is red.";
            }
            {
              role = "assistant";
              content = "Can you paste the last lines of the build log?";
            }
            {
              role = "user";
              content = "error: identifier \"__nv_bfloat16\" is undefined in ggml-cuda/convert.cu, then ninja: build stopped. Can you find the cause, fix the package, and open a PR against staging?";
            }
          ];
        };
      };

  bench = pkgs.writeShellApplication {
    name = "d1-bench";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.gawk
      pkgs.gnused
      pkgs.jq
      config.services.comin.package
    ];
    text = ''
      url=http://127.0.0.1:${toString port}
      for _ in $(seq 120); do
        curl -fs "$url/health" > /dev/null && break
        sleep 2
      done
      if ! curl -fs "$url/health" > /dev/null; then
        echo "d1-bench: server not up after 4 minutes" >&2
        exit 1
      fi

      # Milliseconds for one request; the answer is checked so a failed or
      # empty answer is not counted as fast.
      time_one() {
        local out ms
        out="$(curl -fsS -o /tmp/d1-bench-answer.json -w '%{time_total}' \
          -H 'Content-Type: application/json' --data @"$1" "$url/v1/systemone")"
        jq -e '.answers.route.choice' /tmp/d1-bench-answer.json > /dev/null
        ms="$(awk -v t="$out" 'BEGIN { printf "%d", t * 1000 }')"
        echo "$ms"
      }

      summary=""
      ${lib.concatMapStrings (name: ''
        first="$(time_one ${requests.${name}})"
        answer="$(jq -r '"\(.answers.route.choice) \(.answers.route.confidence * 100 | round)%"' /tmp/d1-bench-answer.json)"
        runs=()
        for _ in 1 2 3 4 5; do runs+=("$(time_one ${requests.${name}})"); done
        median="$(printf '%s\n' "''${runs[@]}" | sort -n | sed -n 3p)"
        echo "d1-bench: ${name}: first $first ms, median of 5 $median ms (runs ''${runs[*]}), answer $answer"
        summary="$summary ${name} $median/$first ms ($answer);"
      '') (lib.attrNames requests)}

      used="$(${smi} --id=${gpu} --query-gpu=memory.used,memory.total --format=csv,noheader,nounits)"
      echo "d1-bench: GTX 1660 SUPER memory used, total (MiB): $used"
      description="median/first:$summary VRAM $(cut -d, -f1 <<< "$used") MiB"
      echo "d1-bench: $description"

      # VRAM on both cards at the same moment, with each GPU program's own
      # share (Nemotron on the 3050 included), so one status shows it all.
      # nvidia-smi gives a program's whole command line as its name; only
      # the program file's name is kept, so the status stays short.
      vram="$(${smi} --query-gpu=name,memory.used,memory.total --format=csv,noheader,nounits \
        | awk -F', ' '{ sub(/NVIDIA GeForce /, "", $1); printf "%s %s/%s MiB; ", $1, $2, $3 }')"
      apps="$(${smi} --query-compute-apps=process_name,used_memory --format=csv,noheader,nounits \
        | awk -F', ' '{ split($1, w, " "); n = w[1]; sub(/.*\//, "", n); printf "%s %s MiB; ", n, $2 }')"
      echo "d1-bench: cards: $vram"
      echo "d1-bench: programs: $apps"

      # The commit whose system is running now (as in core/deploy-report).
      current="$(readlink -f /run/current-system)"
      sha="$(comin status --json | jq -r --arg out "$current" '
        [.store.deployments[] | select(.generation.out_path == $out)]
        | sort_by(.ended_at) | last | .generation.selected_commit_id // empty')"
      token=/run/agenix/github-deploy-status
      post_status() {
        local body
        body="$(jq -n --arg c "$1" --arg d "$(printf '%s' "$2" | cut -c 1-140)" \
          '{state: "success", context: $c, description: $d}')"
        curl --fail-with-body --silent --show-error --max-time 30 --retry 3 \
          -X POST \
          -H "Accept: application/vnd.github+json" \
          -H "X-GitHub-Api-Version: 2022-11-28" \
          -H @<(printf 'Authorization: Bearer %s\n' "$(tr -d '\r\n' < "$token")") \
          --data "$body" \
          "https://api.github.com/repos/riley1802/Nix-forge/statuses/$sha" > /dev/null
      }
      if [[ -n "$sha" && -r "$token" ]]; then
        post_status bench/d1 "$description"
        post_status vram/cards "$vram"
        post_status vram/programs "$apps"
      fi
    '';
  };
in
{
  options.my.services.d1.enable =
    lib.mkEnableOption "Liquid d1-2B decision model on the GTX 1660 SUPER";

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.hardware.nvidia.enable;
        message = "services/d1 needs hardware/nvidia (nixctl enable hardware/nvidia)";
      }
      {
        assertion = !config.my.services.spark.enable;
        message = "services/d1 and services/spark both need the GTX 1660 SUPER; turn one off";
      }
    ];

    systemd.services.d1 = {
      description = "Liquid d1-2B decision model (GTX 1660 SUPER)";
      after = [ "network.target" ];
      wantedBy = [ "multi-user.target" ];
      startLimitIntervalSec = 600;
      startLimitBurst = 3;
      environment.HOME = "/var/lib/d1";
      serviceConfig = {
        DynamicUser = true;
        StateDirectory = "d1";
        WorkingDirectory = "/var/lib/d1";
        ExecStart = run;
        Restart = "on-failure";
        RestartSec = 10;
        RestartPreventExitStatus = [ guardExit ];
        TimeoutStopSec = 20;
        MemoryMax = "6G";
        # CUDA JIT and the driver need writable executable pages, and the
        # GPU device nodes are not visible inside a user namespace.
        MemoryDenyWriteExecute = false;
        PrivateUsers = false;
        PrivateDevices = false;
      };
    };

    # Runs once per deploy that changes it or the server, not on a timer.
    systemd.services.d1-bench = {
      description = "Measure d1-2B decision time and VRAM";
      after = [
        "d1.service"
        "network-online.target"
      ];
      wants = [ "network-online.target" ];
      requires = [ "d1.service" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = lib.getExe bench;
        PrivateTmp = true;
      };
    };
  };
}
