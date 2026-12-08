# Android app testing for Riley and his coding agents (Claude Code, Cursor,
# Google's Antigravity CLI, `agy`, and Qwen Code on Qwen3.6): build, install, look at, tap through
# and debug Cassini (and any other app) like a developer, not only unit tests.
#
# Riley's picks, Dec 3 2026:
# - Both test tools: mobile-mcp to explore and debug, Maestro to save the
#   working steps as flows that rerun on every build.
# - Both devices: an emulator on this machine and the Fold 7 on a USB cable.
#   No wireless debugging.
# - Android Studio, pointed at this same Nix-built SDK (one source of truth).
#
# What this module puts on the machine:
# - One Android SDK (platform tools, emulator, API 36 Google APIs x86_64 image,
#   build tools), linked at /etc/android-sdk so ANDROID_HOME never moves.
# - android-studio wired to that SDK, Maestro, scrcpy, JDK 17.
# - `android-emu`: start/stop/status for the test emulator (headless by default).
# - `android-agents-setup`: registers both MCP servers with Claude Code, Cursor
#   agy and Qwen Code, and installs the testing guide as a skill for Claude
#   Code and Qwen Code.
#
# USB: NixOS 26.05 removed programs.adb; systemd 258's uaccess rules give the
# logged-in user the phone. Nothing else is needed for the cable.
# Licence: turning this on accepts Google's Android SDK licence
# (android_sdk.accept_license below), the same terms Studio shows.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.dev.android-testing;

  apiLevel = "36";
  buildToolsVersion = "36.0.0";
  sdkRoot = "/etc/android-sdk";
  imagePackage = "system-images;android-${apiLevel};google_apis;x86_64";

  androidComposition = pkgs.androidenv.composeAndroidPackages {
    platformVersions = [ apiLevel ];
    buildToolsVersions = [
      "35.0.0"
      buildToolsVersion
    ];
    includeEmulator = true;
    includeSystemImages = true;
    systemImageTypes = [ "google_apis" ];
    abiVersions = [ "x86_64" ];
  };
  sdk = androidComposition.androidsdk;

  # mobile-mcp is not in nixpkgs. It runs through npx at this exact version,
  # so an update is a one-line change here.
  mobileMcpVersion = "1.0.21";

  mcpServers = {
    maestro = {
      command = "${pkgs.maestro}/bin/maestro";
      args = [ "mcp" ];
      env.ANDROID_HOME = sdkRoot;
    };
    mobile = {
      command = "${pkgs.nodejs}/bin/npx";
      args = [
        "-y"
        "@mobilenext/mobile-mcp@${mobileMcpVersion}"
      ];
      env = {
        ANDROID_HOME = sdkRoot;
        PATH = "${sdk}/bin:${pkgs.nodejs}/bin:/run/current-system/sw/bin";
      };
    };
  };
  mcpJson = pkgs.writeText "android-mcp-servers.json" (builtins.toJSON mcpServers);

  guide = ./android-testing-guide.md;

  android-emu = pkgs.writeShellApplication {
    name = "android-emu";
    runtimeInputs = [
      sdk
      pkgs.coreutils
      pkgs.gnugrep
    ];
    text = ''
      # Test emulator for Cassini and other apps.
      #   android-emu start [--window]   boot it (headless unless --window)
      #   android-emu stop               shut it down
      #   android-emu status             is it running and booted
      #   android-emu reset              delete it; the next start makes a fresh one
      export ANDROID_HOME=${sdkRoot}
      export ANDROID_SDK_ROOT=${sdkRoot}
      name=cassini-test
      avd_dir="''${ANDROID_AVD_HOME:-$HOME/.android/avd}"
      log="''${XDG_STATE_HOME:-$HOME/.local/state}/android-emu.log"
      mkdir -p "$(dirname "$log")"

      running_serial() {
        adb devices | grep -o '^emulator-[0-9]*' | head -n1 || true
      }

      create() {
        if avdmanager list avd -c | grep -qx "$name"; then
          return
        fi
        # Closest foldable profile this cmdline-tools knows, else a Pixel.
        device=""
        for d in pixel_9_pro_fold pixel_fold pixel_8; do
          if avdmanager list device -c | grep -qx "$d"; then
            device="$d"
            break
          fi
        done
        echo "Creating emulator $name (device profile: ''${device:-default})" >&2
        args=(create avd --force -n "$name" -k "${imagePackage}")
        if [ -n "$device" ]; then args+=(-d "$device"); fi
        echo no | avdmanager "''${args[@]}"
        cfgfile="$avd_dir/$name.avd/config.ini"
        {
          echo "hw.ramSize=4096"
          echo "hw.cpu.ncore=4"
          echo "hw.keyboard=yes"
          echo "disk.dataPartition.size=8G"
        } >> "$cfgfile"
      }

      cmd="''${1:-status}"
      case "$cmd" in
        start)
          if [ -n "$(running_serial)" ]; then
            echo "Already running: $(running_serial)"
            exit 0
          fi
          if [ ! -r /dev/kvm ] || [ ! -w /dev/kvm ]; then
            echo "No access to /dev/kvm. Log out and back in once after the first switch (kvm group)." >&2
            exit 1
          fi
          create
          window=(-no-window)
          if [ "''${2:-}" = "--window" ]; then window=(); fi
          # SwiftShader renders on the CPU, so the emulator never takes VRAM
          # from the RTX 3050 (displays) or the 1660 Super (voice).
          nohup emulator -avd "$name" "''${window[@]}" -gpu swiftshader \
            -no-boot-anim -no-audio -no-snapshot-save </dev/null >"$log" 2>&1 &
          pid=$!
          # Give up after 5 minutes, or at once if the emulator exits, so a
          # failed start never leaves an agent waiting forever.
          deadline=$((SECONDS + 300))
          fail() {
            echo "$1 Last lines of $log:" >&2
            tail -n 20 "$log" >&2
            exit 1
          }
          until [ -n "$(running_serial)" ]; do
            kill -0 "$pid" 2>/dev/null || fail "The emulator exited before it showed up in adb."
            [ "$SECONDS" -lt "$deadline" ] || fail "The emulator did not show up in adb within 5 minutes."
            sleep 2
          done
          until [ "$(adb -s "$(running_serial)" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; do
            kill -0 "$pid" 2>/dev/null || fail "The emulator exited while booting."
            [ "$SECONDS" -lt "$deadline" ] || fail "The emulator did not finish booting within 5 minutes."
            sleep 3
          done
          echo "Booted: $(running_serial) (log: $log)"
          ;;
        stop)
          s="$(running_serial)"
          if [ -z "$s" ]; then echo "Not running."; exit 0; fi
          adb -s "$s" emu kill
          echo "Stopped $s"
          ;;
        status)
          s="$(running_serial)"
          if [ -z "$s" ]; then echo "Not running."; exit 0; fi
          echo "$s booted=$(adb -s "$s" shell getprop sys.boot_completed | tr -d '\r')"
          ;;
        reset)
          if [ -n "$(running_serial)" ]; then echo "Stop it first: android-emu stop" >&2; exit 1; fi
          avdmanager delete avd -n "$name"
          ;;
        *)
          echo "usage: android-emu start [--window] | stop | status | reset" >&2
          exit 2
          ;;
      esac
    '';
  };

  android-agents-setup = pkgs.writeShellApplication {
    name = "android-agents-setup";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
    ];
    text = ''
      # Registers the Android test tools (mobile-mcp + Maestro) with every
      # coding agent on this machine. Safe to run again: it replaces only its
      # own two entries and leaves everything else in each file alone.
      servers=${mcpJson}

      merge() {
        file="$1"
        mkdir -p "$(dirname "$file")"
        if [ -s "$file" ]; then
          cp "$file" "$file.bak"
          jq --slurpfile s "$servers" '.mcpServers = ((.mcpServers // {}) + $s[0])' "$file.bak" > "$file"
        else
          jq -n --slurpfile s "$servers" '{mcpServers: $s[0]}' > "$file"
        fi
        echo "OK  $file"
      }

      # Cursor: user-wide MCP servers.
      merge "$HOME/.cursor/mcp.json"
      # Antigravity CLI (agy): user-wide MCP servers.
      merge "$HOME/.gemini/config/mcp_config.json"

      # Qwen Code (qwen-code.nix): same mcpServers key, plus the guide as a
      # skill. Only when it is installed, so its settings file isn't made
      # for nothing.
      if command -v qwen >/dev/null 2>&1; then
        merge "$HOME/.qwen/settings.json"
        qskill="$HOME/.qwen/skills/android-ui-testing"
        mkdir -p "$qskill"
        install -m 0644 ${guide} "$qskill/SKILL.md"
        echo "OK  $qskill/SKILL.md"
      fi

      # Claude Code: user scope, through its own CLI (it owns ~/.claude.json).
      if command -v claude >/dev/null 2>&1; then
        for name in maestro mobile; do
          claude mcp remove --scope user "$name" >/dev/null 2>&1 || true
          claude mcp add-json --scope user "$name" "$(jq -c --arg n "$name" '.[$n]' "$servers")"
        done
        echo "OK  Claude Code (user scope)"
        skill="$HOME/.claude/skills/android-ui-testing"
        mkdir -p "$skill"
        install -m 0644 ${guide} "$skill/SKILL.md"
        echo "OK  $skill/SKILL.md"
      else
        echo "SKIP Claude Code: 'claude' is not on PATH. Run this again after it is installed."
      fi

      echo "Guide for any agent: /etc/android-testing/GUIDE.md"
      echo "RESULT: done. Restart Cursor and agy so they load the new servers."
    '';
  };

  # The overnight agent on Minty reaches the phone tools through this, and
  # only this: its SSH key is authorized with command="android-remote-gate",
  # so whatever it asks for, sshd runs this script, which reads the request
  # from $SSH_ORIGINAL_COMMAND (Riley's pick, Dec 8 2026: a phone-tools key,
  # not the laptop's full login).
  android-remote-gate = pkgs.writeShellApplication {
    name = "android-remote-gate";
    runtimeInputs = [
      sdk
      android-emu
      pkgs.coreutils
      pkgs.findutils
    ];
    text = ''
      export ANDROID_HOME=${sdkRoot}
      export ANDROID_SDK_ROOT=${sdkRoot}
      export PATH="$PATH:/run/current-system/sw/bin"
      inbox="''${XDG_DATA_HOME:-$HOME/.local/share}/android-remote/inbox"
      max_apk_bytes=$((500 * 1024 * 1024))

      usage() {
        cat >&2 <<'USAGE'
      This key only runs the phone tools. Allowed:
        mobile                    mobile-mcp server (stdio)
        maestro                   Maestro MCP server (stdio)
        devices                   list connected devices
        emu start|stop|status     the test emulator (headless)
        emu reset                 delete the emulator (stop it first); the next start makes a fresh one
        put-apk NAME.apk          read an APK on stdin, print where it was saved
        logcat SERIAL [crash]     recent log lines (or the crash log) of one device
      USAGE
        exit 2
      }

      # Split on spaces only; no shell ever sees the request.
      read -r -a req <<<"''${SSH_ORIGINAL_COMMAND:-}"
      [ "''${#req[@]}" -gt 0 ] || usage

      serial_ok() { [[ "$1" =~ ^[A-Za-z0-9._:-]{1,64}$ ]]; }

      # One adb server, started away from this SSH channel so the session can close.
      adb start-server </dev/null >/dev/null 2>&1 || true

      case "''${req[0]}" in
        mobile)
          [ "''${#req[@]}" -eq 1 ] || usage
          export PATH="${sdk}/bin:${pkgs.nodejs}/bin:/run/current-system/sw/bin"
          exec ${pkgs.nodejs}/bin/npx -y "@mobilenext/mobile-mcp@${mobileMcpVersion}"
          ;;
        maestro)
          [ "''${#req[@]}" -eq 1 ] || usage
          exec ${pkgs.maestro}/bin/maestro mcp
          ;;
        devices)
          [ "''${#req[@]}" -eq 1 ] || usage
          exec adb devices -l
          ;;
        emu)
          [ "''${#req[@]}" -eq 2 ] || usage
          case "''${req[1]}" in
            start | stop | status | reset) exec android-emu "''${req[1]}" </dev/null ;;
            *) usage ;;
          esac
          ;;
        put-apk)
          [ "''${#req[@]}" -eq 2 ] || usage
          name="''${req[1]}"
          [[ "$name" =~ ^[A-Za-z0-9._-]{1,100}\.apk$ ]] || {
            echo "put-apk: the name must look like app-debug.apk (letters, digits, . _ -)" >&2
            exit 2
          }
          mkdir -p "$inbox"
          # Uploads older than 3 days go, so the inbox never grows.
          find "$inbox" -type f -mtime +3 -delete
          tmp="$(mktemp "$inbox/.upload.XXXXXX")"
          trap 'rm -f "$tmp"' EXIT
          head -c "$((max_apk_bytes + 1))" >"$tmp"
          size="$(stat -c %s "$tmp")"
          if [ "$size" -gt "$max_apk_bytes" ]; then
            echo "put-apk: bigger than 500 MB, not saved" >&2
            exit 1
          fi
          if [ "$size" -eq 0 ]; then
            echo "put-apk: nothing arrived on stdin" >&2
            exit 1
          fi
          mv "$tmp" "$inbox/$name"
          trap - EXIT
          echo "$inbox/$name"
          ;;
        logcat)
          if [ "''${#req[@]}" -lt 2 ] || [ "''${#req[@]}" -gt 3 ]; then usage; fi
          serial_ok "''${req[1]}" || usage
          if [ "''${#req[@]}" -eq 3 ]; then
            [ "''${req[2]}" = crash ] || usage
            exec adb -s "''${req[1]}" logcat -d -v time -b crash
          fi
          exec adb -s "''${req[1]}" logcat -d -v time -t 3000
          ;;
        *)
          usage
          ;;
      esac
    '';
  };
in
{
  options.my.dev.android-testing = {
    enable = lib.mkEnableOption "Android app testing for Riley and his coding agents (SDK, emulator, Studio, Maestro, mobile-mcp)";

    remoteAgentKeys = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "ssh-ed25519 AAAA... overnight-phone" ];
      description = ''
        SSH public keys that may use the phone tools on this machine over the
        tailnet, and nothing else: each is authorized with
        command="android-remote-gate",restrict, so it can start the emulator,
        the mobile-mcp and Maestro servers, copy in an APK and read logs, but
        gets no shell, no port forwarding and no other command.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    nixpkgs.config.android_sdk.accept_license = true;

    environment = {
      etc = {
        "android-sdk".source = "${sdk}/libexec/android-sdk";
        "android-testing/GUIDE.md".source = guide;
        "android-testing/mcp-servers.json".source = mcpJson;
      };

      sessionVariables = {
        ANDROID_HOME = sdkRoot;
        ANDROID_SDK_ROOT = sdkRoot;
        # scrcpy and Maestro use this adb, so only one adb server ever runs.
        ADB = "${sdkRoot}/platform-tools/adb";
        # Gradle's own aapt2 download is a generic Linux binary that NixOS
        # cannot run; use the SDK's.
        GRADLE_OPTS = "-Dorg.gradle.project.android.aapt2FromMavenOverride=${sdkRoot}/build-tools/${buildToolsVersion}/aapt2";
      };

      systemPackages = [
        sdk
        (pkgs.android-studio.withSdk sdk)
        pkgs.maestro
        pkgs.scrcpy
        pkgs.jdk17
        android-emu
        android-agents-setup
        android-remote-gate
      ];
    };

    # The emulator needs hardware virtualisation (kvm-intel is already loaded).
    users.users.${config.my.user} = {
      extraGroups = [ "kvm" ];
      openssh.authorizedKeys.keys = map (
        key: ''command="${android-remote-gate}/bin/android-remote-gate",restrict ${key}''
      ) cfg.remoteAgentKeys;
    };

    assertions = [
      {
        assertion = cfg.remoteAgentKeys == [ ] || config.services.openssh.enable;
        message = "my.dev.android-testing.remoteAgentKeys needs the SSH server (my.network.openssh.enable).";
      }
    ];
  };
}
