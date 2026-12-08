# Qwen Code (Qwen's own terminal coding agent) on the desktop, talking to
# Qwen3.6 on Minty through PolyStrata over Tailscale.
#
# Riley's picks, Dec 8 2026:
# - Qwen3.6 on Minty must be able to drive the Android UI testing, next to
#   Claude Code, Cursor and agy.
# - Qwen Code is the program that drives it (picked over opencode).
# - Thinking off. Tested on Minty Dec 8: off passed all 6 checks at 0.1 to
#   15 s a step; on took 25 to 114 s and one picture check timed out at 300 s.
#
# What this module puts on the machine:
# - `qwen`: Qwen Code from nixpkgs-unstable (see core/overlays.nix), wrapped so
#   it reads the PolyStrata key from ~/.config/polystrata/api-key each start.
#   The key never goes into the Nix store or ~/.qwen.
# - `qwen-code-setup`: writes the PolyStrata model into ~/.qwen/settings.json
#   (only its own keys; everything else in the file stays), and copies the
#   key from Minty over `ssh laptop` if the desktop has none yet.
# The Android test tools (mobile-mcp, Maestro) and the testing skill are added
# to Qwen Code by `android-agents-setup` (android-testing.nix), like for the
# other agents.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.dev.qwen-code;

  keyFile = "$HOME/.config/polystrata/api-key";

  provider = {
    id = cfg.model;
    name = "Qwen3.6 on Minty (PolyStrata)";
    envKey = "POLYSTRATA_API_KEY";
    inherit (cfg) baseUrl;
    generationConfig = {
      # A cold model load on Minty plus a picture can take a minute.
      timeout = 600000;
      maxRetries = 2;
      contextWindowSize = 131072;
      # Without this, Qwen Code replaces screenshots with a text note.
      modalities.image = true;
    }
    # Sent with every request. PolyStrata hands chat_template_kwargs to
    # Qwen3.6's chat template, which skips the thinking step.
    // lib.optionalAttrs (!cfg.thinking) {
      extra_body.chat_template_kwargs.enable_thinking = false;
    };
  };
  providerJson = pkgs.writeText "qwen-code-polystrata.json" (builtins.toJSON provider);

  qwen = pkgs.writeShellScriptBin "qwen" ''
    if [ -z "''${POLYSTRATA_API_KEY:-}" ] && [ -r "${keyFile}" ]; then
      POLYSTRATA_API_KEY="$(tr -d '\n\r' < "${keyFile}")"
      export POLYSTRATA_API_KEY
    fi
    exec ${lib.getExe pkgs.qwen-code} "$@"
  '';

  qwen-code-setup = pkgs.writeShellApplication {
    name = "qwen-code-setup";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.jq
      pkgs.openssh
    ];
    text = ''
      # Points Qwen Code at Qwen3.6 on PolyStrata. Safe to run again.
      settings="$HOME/.qwen/settings.json"
      key="${keyFile}"
      mkdir -p "$(dirname "$settings")"

      if [ -s "$settings" ]; then
        cp "$settings" "$settings.bak"
      else
        echo '{}' > "$settings.bak"
      fi
      # Replace only the PolyStrata entry; keep other providers. Set the
      # default model and sign-in type only when the file has none.
      jq --slurpfile p ${providerJson} --argjson stats ${lib.boolToString cfg.usageStatistics} '
        .modelProviders.openai = (((.modelProviders.openai // []) | map(select(.id != $p[0].id))) + $p)
        | .security.auth.selectedType //= "openai"
        | .model.name //= $p[0].id
        | .privacy.usageStatisticsEnabled = $stats
      ' "$settings.bak" > "$settings"
      echo "OK   $settings (model ${cfg.model})"

      if [ -s "$key" ]; then
        echo "OK   key found at $key"
      else
        mkdir -p "$(dirname "$key")"
        chmod 700 "$(dirname "$key")"
        umask 077
        if ssh -o BatchMode=yes -o ConnectTimeout=8 laptop 'cat ~/.config/polystrata/api-key' > "$key.tmp" 2>/dev/null && [ -s "$key.tmp" ]; then
          mv "$key.tmp" "$key"
          echo "OK   key copied from Minty to $key"
        else
          rm -f "$key.tmp"
          echo "MISS no key at $key, and 'ssh laptop' could not fetch it."
          echo "     Paste it by hand: see /etc/qwen-code/GUIDE.md, step 2."
          exit 1
        fi
      fi

      code="$(curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $(tr -d '\n\r' < "$key")" ${cfg.baseUrl}/models || true)"
      if [ "$code" = 200 ]; then
        echo "OK   PolyStrata answers with this key"
      else
        echo "WARN PolyStrata answered HTTP $code (000 means not reachable; 401 means wrong key)"
      fi
      echo "RESULT: done. Start it with: qwen"
    '';
  };
in
{
  options.my.dev.qwen-code = {
    enable = lib.mkEnableOption "Qwen Code, using Qwen3.6 on Minty through PolyStrata";
    baseUrl = lib.mkOption {
      type = lib.types.str;
      default = "https://rileys-minty.taile9f484.ts.net:8090/v1";
      description = "PolyStrata's OpenAI-style address (the /v1 root).";
    };
    model = lib.mkOption {
      type = lib.types.str;
      default = "qwen3.6-35b-a3b-ud-q3_k_m";
      description = "PolyStrata model name. Qwen3.6 is the one that reads pictures.";
    };
    thinking = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Let Qwen3.6 think before it answers. Off is much faster (Riley's pick).";
    };
    usageStatistics = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Let Qwen Code send usage statistics to Qwen's servers.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment = {
      systemPackages = [
        qwen
        qwen-code-setup
      ];
      etc."qwen-code/GUIDE.md".source = ../../docs/guides/qwen-code.md;
    };
  };
}
