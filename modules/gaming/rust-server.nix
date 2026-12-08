# Rust (the Facepunch game) dedicated server with Carbon, tailnet only.
# Riley asked for it on Dec 8 2026 and picked every setting himself:
# - Mod framework: Carbon (https://carbonmod.gg), MIT licence.
# - Runs as a native systemd service, not a container.
# - Rates: "everything 10000x, absolutely everything", smelting included.
#   Gather, pickup, quarry and excavator 10000x (Carbon's Gather Manager),
#   stacks 10000x (Carbon's Stack Manager), crafting instant
#   (CraftingController, 0 = instant), loot and scrap 10000x with the
#   blueprint weight at its maximum, 1.0 (BetterLoot), smelting speed and
#   output 10000x (Quick Smelt). Fuel use per smelted item stays vanilla.
# - Map: procedural, size 3000, random seed (a new one each forced wipe).
# - 10 player slots.
# - Wipes: Facepunch's monthly forced wipe only. No extra wipe timer.
#   The server picks up Facepunch's update only when it restarts, so it
#   restarts itself on wipe day, the first Thursday of the month at 2 PM
#   Central (Riley's pick, Dec 8 2026). Facepunch ships around 1 PM.
# - Reach: tailnet only. Game, query and RCON ports open on tailscale0 only.
#   No port forward, no LAN.
# - Easy Anti-Cheat off (Riley's ask, Dec 8 2026). Facepunch's launcher
#   starts EAC, which doesn't run on Linux, so his Steam starts
#   RustClient.exe directly and the client has no EAC. Such a client can
#   join only a server with server.secure 0 and server.encryption 0.
#   server.eac 0 is set too: three hosting guides list it, a uMod forum
#   post says it was removed years ago; an unknown convar is ignored.
#   With EAC off the server leaves the in-game server list, which a
#   tailnet-only server isn't in anyway.
#
# How it runs:
# - rust-server-update (oneshot, before every start): SteamCMD installs or
#   updates app 258550, then the latest Carbon Linux build is unpacked over
#   it, then any missing uMod plugin is downloaded. If the network is down,
#   the game still starts on what is already installed. It skips all of
#   that when it last succeeded under an hour ago, so a crash restart does
#   not redo a full SteamCMD verify. The wipe-day unit clears that mark.
# - rust-server: carbon.sh (Carbon's own launcher: it sets LD_PRELOAD to
#   Unity Doorstop and starts RustDedicated) run by bash inside steam-run,
#   which gives the game the usual Linux library paths it expects. bash
#   runs it because Carbon's tarball ships carbon.sh without the execute bit
#   (mode 644 in the Dec 3 2026 build), and every update unpacks it again.
# - A start that keeps failing stops after 5 tries in 15 minutes and the
#   unit shows as failed, instead of looping.
# - rust-server-rates: puts the 10000x values into the config files that
#   Carbon and the plugins write on their first start, and restarts the
#   server once when it changed something. A path unit starts it whenever a
#   new config file appears.
#
# Facepunch: 12 GB RAM and 15 GB disk recommended
# (https://wiki.facepunch.com/rust/Creating-a-server).
# Full guide: docs/guides/rust-server.md
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.gaming.rust-server;
  user = "rust-server";
  dir = "/var/lib/rust-server";
  game = "${dir}/server";
  identity = "rileys-10000x";
  rate = 10000;

  gamePort = 28015; # UDP, players
  rconPort = 28016; # TCP, WebRCON
  queryPort = 28017; # UDP, server browser query

  carbonUrl = "https://github.com/CarbonCommunity/Carbon/releases/download/production_build/Carbon.Linux.Release.tar.gz";
  plugins = [
    "CraftingController"
    "BetterLoot"
    "QuickSmelt"
  ];

  update = pkgs.writeShellApplication {
    name = "rust-server-update";
    runtimeInputs = with pkgs; [
      steamcmd
      curl
      gnutar
      gzip
      coreutils
    ];
    text = ''
      cd ${dir}
      mkdir -p ${game}

      # Updated under an hour ago: a crash restart or a rates restart, not a
      # new day. Skip the SteamCMD verify, the Carbon download and plugins.
      if [ -n "$(find ${dir}/updated-at -mmin -60 2>/dev/null)" ]; then
        echo "rust-server-update: updated under an hour ago, skipping"
        exit 0
      fi

      # +force_install_dir must come before +login.
      steam_ok=1
      steamcmd +force_install_dir ${game} +login anonymous \
        +app_update 258550 validate +quit \
        || { steam_ok=0; echo "rust-server-update: SteamCMD failed, keeping the installed build"; }

      # Carbon matches the current Rust build, so take the newest
      # production build each start. Unpacking keeps configs and plugins.
      if curl -fsSL --retry 3 -o carbon.tar.gz.part ${carbonUrl}; then
        mv carbon.tar.gz.part carbon.tar.gz
        tar -xzf carbon.tar.gz -C ${game}
      else
        rm -f carbon.tar.gz.part
        echo "rust-server-update: Carbon download failed, keeping the installed one"
      fi

      mkdir -p ${game}/carbon/plugins
      for p in ${lib.escapeShellArgs plugins}; do
        if [ ! -s "${game}/carbon/plugins/$p.cs" ]; then
          curl -fsSL --retry 3 -o "${game}/carbon/plugins/$p.cs.part" \
            "https://umod.org/plugins/$p.cs" \
            && mv "${game}/carbon/plugins/$p.cs.part" "${game}/carbon/plugins/$p.cs" \
            || echo "rust-server-update: could not download $p"
        fi
      done

      # Only a SteamCMD success counts, so a failed one is tried again at the
      # next start.
      if [ "$steam_ok" = 1 ]; then touch ${dir}/updated-at; fi
    '';
  };

  # A new random seed at each forced wipe, and only then. The save file name
  # contains the seed, so a seed change is a wipe. A forced wipe is the first
  # Thursday of the month and always ships a new Rust build. The seed
  # changes when a new wipe month has started AND the build ID changed since
  # the seed was made, so a restart on wipe morning before Facepunch's
  # update, or a mid-month patch, keeps the current map.
  prepare = pkgs.writeShellApplication {
    name = "rust-server-prepare";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      gnused
    ];
    text = ''
      cd ${dir}
      export TZ=America/Chicago

      # Two uMod plugins call Rust APIs that Facepunch removed, so Carbon
      # can't compile them (seen on the desktop, Dec 8 2026). Each edit only
      # matches the broken code, so a fixed upstream file is left alone.
      # - CraftingController 3.3.7: ItemCraftTask.cancelled is gone. The
      #   instant bulk craft already returns true, which stops the task, so
      #   the line is dropped (same as the MIT hotfix by MajikTom).
      # - Quick Smelt 5.1.x: ItemModCookable.CanBeCookedByAtTemperature is
      #   gone. It was lowTemp < temperature < highTemp, so that goes inline
      #   (the fallback the QuickSmeltFix fork uses).
      plugins=${game}/carbon/plugins
      if [ -f "$plugins/CraftingController.cs" ]; then
        sed -i '/^[[:space:]]*task\.cancelled = true;[[:space:]]*$/d' "$plugins/CraftingController.cs"
      fi
      if [ -f "$plugins/QuickSmelt.cs" ]; then
        sed -i 's/cookable\.CanBeCookedByAtTemperature(temperature)/(temperature > cookable.lowTemp \&\& temperature < cookable.highTemp)/g' \
          "$plugins/QuickSmelt.cs"
      fi

      first_thursday() { # $1 = YYYY-MM
        for d in 1 2 3 4 5 6 7; do
          if [ "$(date -d "$1-0$d" +%u)" = 4 ]; then echo "$1-0$d"; return; fi
        done
      }
      this_month=$(date +%Y-%m)
      if [ "$(date +%s)" -ge "$(date -d "$(first_thursday "$this_month") 12:00" +%s)" ]; then
        period=$this_month
      else
        period=$(date -d "$this_month-01 -1 month" +%Y-%m)
      fi
      build=$(grep -o '"buildid"[[:space:]]*"[0-9]*"' ${game}/steamapps/appmanifest_258550.acf 2>/dev/null \
        | grep -o '[0-9]*"$' | tr -d '"' || true)

      if [ ! -s seed ] \
        || { [ "$(cat seed-period 2>/dev/null)" != "$period" ] \
             && [ "$(cat seed-build 2>/dev/null)" != "$build" ]; }; then
        shuf -i 1-2147483647 -n 1 > seed
        echo "$period" > seed-period
        echo "$build" > seed-build
        echo "rust-server: new map seed $(cat seed) for wipe period $period"
      fi

      # RCON password: made once, kept in the state directory, never in git.
      if [ ! -s rcon-password ]; then
        # No `tr < /dev/urandom | head`: with pipefail, tr's SIGPIPE fails it.
        pw=$(head -c 64 /dev/urandom | base64 -w0 | tr -dc 'A-Za-z0-9')
        (umask 077; printf '%s' "''${pw:0:32}" > rcon-password)
      fi

      # Rust reads server/<identity>/cfg/server.cfg at start.
      mkdir -p ${game}/server/${identity}/cfg
      (umask 077; echo "rcon.password \"$(cat rcon-password)\"" > ${game}/server/${identity}/cfg/server.cfg)
    '';
  };

  start = pkgs.writeShellScript "rust-server-start" ''
    cd ${game}
    # bash, not ./carbon.sh: Carbon's tarball ships it without +x.
    exec ${pkgs.steam-run}/bin/steam-run ${pkgs.bash}/bin/bash ${game}/carbon.sh \
      -batchmode -nographics -logfile - \
      +server.identity ${identity} \
      +server.hostname "Riley's 10000x" \
      +server.description "Tailnet only. Everything 10000x." \
      +server.level "Procedural Map" \
      +server.worldsize 3000 \
      +server.seed "$(cat ${dir}/seed)" \
      +server.maxplayers 10 \
      +server.port ${toString gamePort} \
      +server.queryport ${toString queryPort} \
      +rcon.port ${toString rconPort} \
      +rcon.web 1 \
      +server.secure 0 \
      +server.encryption 0 \
      +server.eac 0
  '';

  # Edits only keys that already exist in files Carbon and the plugins wrote
  # themselves, so a renamed key is left alone (and logged) instead of
  # adding junk. Prints CHANGED when it rewrote anything.
  rates = pkgs.writeShellApplication {
    name = "rust-server-rates";
    # The jq filters are single-quoted on purpose: jq, not bash, reads $k.
    excludeShellChecks = [ "SC2016" ];
    runtimeInputs = with pkgs; [
      jq
      coreutils
      findutils
      gnugrep
      systemd
    ];
    text = ''
      if [ "''${1:-}" = restart ]; then
        # Carbon and every plugin that loads have written their config files
        # by the time the game logs "Server startup complete". Wait for that
        # line from the current run (up to 40 minutes), so one restart covers
        # everything and a plugin that failed to load cannot stall it.
        for _ in $(seq 240); do
          since=$(systemctl show -p ActiveEnterTimestamp --value rust-server.service)
          if [ -n "$since" ] && journalctl -u rust-server.service --since "$since" \
            --no-pager -q -o cat | grep -q 'Server startup complete'; then
            break
          fi
          sleep 10
        done
        sleep 30 # let the last file finish writing
      fi
      changed=0
      edit() { # $1 = file, $2 = jq filter (must only touch keys that exist)
        local f=$1 tmp
        tmp=$(mktemp)
        if ! jq "$2" "$f" > "$tmp" 2>/dev/null; then
          echo "rust-server-rates: could not read $f yet"; rm -f "$tmp"; return
        fi
        if [ "$(jq -S . "$f")" != "$(jq -S . "$tmp")" ]; then
          cat "$tmp" > "$f"   # keeps the file's owner
          echo "rust-server-rates: set ${toString rate}x in $f"
          changed=1
        fi
        rm -f "$tmp"
      }
      mods=${game}/carbon/modules
      confs=${game}/carbon/configs

      # Carbon's own module files (seen on the desktop, Dec 8 2026): both
      # start with "Enabled": false and every value at 1.0.
      f=$mods/StackManager/config.json
      [ -f "$f" ] && edit "$f" '
        (if has("Enabled") then .Enabled = true else . end)
        | (if (.Config? | type) == "object" and (.Config | has("GlobalMultiplier"))
           then .Config.GlobalMultiplier = ${toString rate} else . end)'

      f=$mods/GatherManager/config.json
      [ -f "$f" ] && edit "$f" '
        (if has("Enabled") then .Enabled = true else . end)
        | if (.Config? | type) == "object" then
            # Every entry, not only "*": Carbon ships per-item lines (seeds,
            # skulls) at 1.0 that would otherwise stay 1x.
            reduce ("Pickup", "Gather", "Quarry", "Excavator") as $k (.;
              if (.Config[$k]? | type) == "object"
              then .Config[$k] |= map_values(${toString rate}) else . end)
          else . end'

      f=$confs/CraftingController.json
      [ -f "$f" ] && edit "$f" '
        with_entries(if (.key | startswith("Default crafting rate multiplier"))
                     then .value = 0 else . end)'

      f=$confs/BetterLoot.json
      [ -f "$f" ] && edit "$f" '
        (if (."Loot Configuration"? | type) == "object" then
           ."Loot Configuration" |= with_entries(
             if .key == "Loot Multiplier" or .key == "Scrap Multipler"
             then .value = ${toString rate} else . end)
         else . end)
        | (if (."General Configuration"? | type) == "object" then
             ."General Configuration" |= with_entries(
               if (.key | startswith("Blueprint Weight")) then .value = 1.0 else . end)
           else . end)'

      f=$confs/QuickSmelt.json
      [ -f "$f" ] && edit "$f" '
        (if has("Use Permission") then ."Use Permission" = false else . end)
        | (if (."Speed Multipliers"? | type) == "object"
           then ."Speed Multipliers".global = ${toString rate} else . end)
        | (if (."Output Multipliers"?.global? | type) == "object"
           then ."Output Multipliers".global.global = ${toString rate} else . end)'

      if [ "$changed" = 1 ] && [ "''${1:-}" = restart ]; then
        # At most one automatic restart per 30 minutes, so a value the game
        # keeps rewriting cannot cause a restart loop.
        stamp=${dir}/rates-restarted
        if [ ! -e "$stamp" ] || [ -n "$(find "$stamp" -mmin +30)" ]; then
          touch "$stamp"
          echo "rust-server-rates: restarting the server to load the new rates"
          systemctl restart --no-block rust-server.service
        else
          echo "rust-server-rates: changed again within 30 minutes, not restarting"
        fi
      fi
    '';
  };

  # Send one console command over WebRCON from this PC and print the answer.
  # Needs root to read the password: `pkexec rust-rcon 'status'`.
  rcon = pkgs.writeShellApplication {
    name = "rust-rcon";
    runtimeInputs = with pkgs; [
      websocat
      jq
      coreutils
    ];
    text = ''
      if [ "$#" -eq 0 ]; then
        echo "usage: pkexec rust-rcon 'console command'" >&2
        exit 2
      fi
      pw=$(cat ${dir}/rcon-password)
      msg=$(jq -cn --arg m "$*" '{Identifier: 4242, Message: $m, Name: "rust-rcon"}')
      # The server also streams its console log on this socket; keep only
      # the reply to our message.
      { echo "$msg"; sleep 3; } \
        | websocat -t "ws://127.0.0.1:${toString rconPort}/$pw" \
        | jq -r 'select(.Identifier == 4242) | .Message'
    '';
  };
in
{
  options.my.gaming.rust-server.enable =
    lib.mkEnableOption "Rust dedicated server with Carbon, 10000x, tailnet only";

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.my.network.tailscale.enable;
        message = "gaming/rust-server is tailnet only and needs network/tailscale";
      }
    ];

    environment.systemPackages = [ rcon ];

    users.users.${user} = {
      isSystemUser = true;
      group = user;
      home = dir;
    };
    users.groups.${user} = { };

    # Tailnet only: game and query (UDP), WebRCON (TCP). Nothing on the LAN.
    networking.firewall.interfaces.tailscale0 = {
      allowedUDPPorts = [
        gamePort
        queryPort
      ];
      allowedTCPPorts = [ rconPort ];
    };

    systemd = {
      services = {
        rust-server-update = {
          description = "Rust server: install or update the game, Carbon and plugins";
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          environment.HOME = dir; # SteamCMD keeps its own files under $HOME
          serviceConfig = {
            Type = "oneshot";
            User = user;
            Group = user;
            StateDirectory = "rust-server";
            StateDirectoryMode = "0750";
            TimeoutStartSec = "1h"; # the first download is about 10 GB
            ExecStart = lib.getExe update;
          };
        };

        rust-server = {
          description = "Rust dedicated server (Carbon, 10000x, tailnet only)";
          wantedBy = [ "multi-user.target" ];
          # A start that keeps failing gives up after 5 tries in 15 minutes
          # and shows as failed (the deploy check sees it), instead of looping.
          startLimitIntervalSec = 900;
          startLimitBurst = 5;
          # Wants, not Requires: a failed update still starts the installed build.
          wants = [
            "rust-server-update.service"
            "network-online.target"
          ];
          after = [
            "rust-server-update.service"
            "network-online.target"
            "tailscaled.service"
          ];
          environment.HOME = dir;
          serviceConfig = {
            User = user;
            Group = user;
            StateDirectory = "rust-server";
            StateDirectoryMode = "0750";
            ExecStartPre = [
              (lib.getExe prepare)
              (lib.getExe rates) # values from last run's config files
            ];
            ExecStart = start;
            Restart = "on-failure";
            RestartSec = "30s";
            TimeoutStartSec = "2h"; # covers the update unit on a first install
            # Rust saves the world when it gets SIGINT, like Ctrl+C at the console.
            KillSignal = "SIGINT";
            TimeoutStopSec = "3min";
          };
        };

        rust-server-wipe-restart = {
          description = "Rust server: restart on wipe day to install Facepunch's update";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = [
              # Clear the "updated under an hour ago" mark so the restart
              # really runs SteamCMD and Carbon's download.
              "${pkgs.coreutils}/bin/rm -f ${dir}/updated-at"
              "${pkgs.systemd}/bin/systemctl try-restart rust-server.service"
            ];
          };
        };

        # First start: Carbon and the plugins write their config files with 1x
        # values. This puts 10000x into them and restarts the server once.
        rust-server-rates = {
          description = "Rust server: apply the 10000x rates to new config files";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe rates} restart";
            TimeoutStartSec = "45min";
          };
        };
      };

      # Wipe day: first Thursday of the month, 2 PM Central. The restart runs
      # a full rust-server-update first, which installs Facepunch's new build and
      # Carbon's matching one. try-restart: if the server is stopped, it stays
      # stopped.
      timers.rust-server-wipe-restart = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "Thu *-*-01..07 14:00:00"; # local time: this host is America/Chicago
          Persistent = false; # a missed wipe day is picked up at the next start anyway
          Unit = "rust-server-wipe-restart.service";
        };
      };

      paths.rust-server-rates = {
        wantedBy = [ "multi-user.target" ];
        pathConfig = {
          PathChanged = [
            "${game}/carbon/configs"
            "${game}/carbon/modules"
            "${game}/carbon/modules/GatherManager"
            "${game}/carbon/modules/StackManager"
          ];
        };
      };
    };
  };
}
