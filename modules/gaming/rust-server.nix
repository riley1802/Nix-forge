# Rust (the Facepunch game) dedicated server with Carbon, tailnet only.
# Riley asked for it on Dec 8 2026 and picked every setting himself:
# - Mod framework: Carbon (https://carbonmod.gg), MIT licence.
# - Runs as a native systemd service, not a container.
# - Rates: "everything 10000x, absolutely everything", smelting included.
#   Gather, pickup, quarry and excavator 10000x (Carbon's Gather Manager),
#   crafting instant
#   (CraftingController, 0 = instant), loot and scrap 10000x with the
#   blueprint weight at its maximum, 1.0 (BetterLoot), smelting speed and
#   output 10000x (Quick Smelt). Fuel use per smelted item stays vanilla.
# - Added Dec 8 2026 while he played, each one his pick:
#   - Stacks: 500,000,000 for every item that stacks in vanilla; guns,
#     tools, clothes and armor (stack 1) stay 1 (Carbon's Stack Manager).
#   - /mymini (Spawn Heli): a minicopter every 10 seconds, 1000 fuel in it.
#   - /backpack (Backpacks): 144 slots, kept when you die.
#   - Barrel and crate spawns: left at vanilla (no verified way found).
# - Map: procedural, size 3000, random seed (a new one each forced wipe).
# - 10 player slots.
# - Wipes: Facepunch's monthly forced wipe only. No extra wipe timer.
#   The server picks up Facepunch's update only when it restarts, so it
#   restarts itself on wipe day, the first Thursday of the month at 2 PM
#   Central (Riley's pick, Dec 8 2026). Facepunch ships around 1 PM.
#   Only if it is running then; otherwise its next start updates.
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
# - rust-server-rates: puts the values into the config files that Carbon
#   and the plugins write themselves. Before each start it edits the files;
#   rust-server-apply (after each start) reloads Carbon's two modules and
#   the plugins over RCON and grants the plugin permissions; a path unit
#   reloads whatever changes while the game runs. No restarts.
#
# When it runs (Riley's pick, Dec 28 2026): only while Rust is open on Minty.
# - It doesn't start at boot. A watcher on Minty (minty/rust-server-watch)
#   notices Rust and keeps one SSH line open to rust-server-minty-open here,
#   which touches a file every 15 seconds while the game is open.
# - rust-server-minty.path sees the first touch and starts
#   rust-server-minty.service, the clock: it starts the game server, and stops
#   it once the file has gone 2 minutes without a touch. The clock runs here,
#   so the server also stops when Minty crashes, sleeps or loses its network.
# - Minty is the only key. The clock runs beside every start, so one made any
#   other way (the Start button, systemctl) also ends after 2 minutes without
#   Rust open on Minty. Other players don't keep it up.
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
  hp = config.my.monitoring.homepage.link;
  user = "rust-server";
  dir = "/var/lib/rust-server";
  game = "${dir}/server";
  identity = "rileys-10000x";
  rate = 10000;
  stack = 500000000; # stack size for every item that stacks in vanilla

  # Plugin permissions for every player (Carbon's "default" group).
  grants = [
    # /mymini, /fmini (bring it to you), /nomini (remove it)
    "spawnheli.minicopter.spawn"
    "spawnheli.minicopter.fetch"
    "spawnheli.minicopter.despawn"
    # /backpack: 144 slots (3 pages of 48), kept when you die
    "backpacks.use"
    "backpacks.gui"
    "backpacks.size.144"
    "backpacks.keepondeath"
  ];

  # Server owners (full admin: F1 console admin commands). Riley asked for
  # it on Dec 8 2026. id is the SteamID64: 17 digits starting 7656.
  owners = [
    {
      id = "76561199122425244";
      name = "Riley";
    }
  ];

  gamePort = 28015; # UDP, players
  rconPort = 28016; # TCP, WebRCON
  queryPort = 28017; # UDP, server browser query

  # Minty's sign of life. In /run, so a reboot forgets it.
  mintyDir = "/run/rust-server-minty";
  mintyFile = "${mintyDir}/open";

  # Minty's end of the line (over SSH, as the login user). It sends a line
  # every 15 seconds while Rust is open there. A dropped connection can leave
  # this running with nobody behind it, so silence ends it.
  mintyOpen = pkgs.writeShellApplication {
    name = "rust-server-minty-open";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      while IFS= read -r -t 60 _; do
        touch ${mintyFile}
      done
    '';
  };

  # The clock. It starts the server once per run, so a Stop by hand holds
  # until Rust has been closed for the limit and is opened again.
  mintyClock = pkgs.writeShellApplication {
    name = "rust-server-minty-clock";
    runtimeInputs = with pkgs; [
      coreutils
      systemd
    ];
    text = ''
      limit=${toString cfg.stopAfter}
      open() { # Minty said so within the limit
        local seen
        seen=$(stat -c %Y ${mintyFile} 2>/dev/null || echo 0)
        [ $(($(date +%s) - seen)) -lt "$limit" ]
      }
      while :; do
        begin=$(date +%s)
        asked=
        while :; do
          if open; then
            if [ -z "$asked" ]; then
              echo "Rust is open on Minty: starting the server"
              # A fresh set of tries, if the last run ended in failures.
              systemctl reset-failed rust-server.service 2>/dev/null || true
              # No waiting: the update and the map load take a while.
              systemctl start --no-block rust-server.service
              asked=1
            fi
          elif [ $(($(date +%s) - begin)) -ge "$limit" ]; then
            break
          fi
          sleep 5
        done
        echo "Rust has not been open on Minty for $limit seconds: stopping the server"
        systemctl stop rust-server.service
        # Opened again while the world was saving: go round once more.
        open || exit 0
      done
    '';
  };

  carbonUrl = "https://github.com/CarbonCommunity/Carbon/releases/download/production_build/Carbon.Linux.Release.tar.gz";
  plugins = [
    "CraftingController"
    "BetterLoot"
    "QuickSmelt"
    "SpawnHeli" # /mymini (SpooksAU, uMod)
    "Backpacks" # /backpack (WhiteThunder, uMod)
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

      # A plugin added to the list is downloaded at the next start, even
      # inside the hour below. Files already there are left alone.
      mkdir -p ${game}/carbon/plugins
      for p in ${lib.escapeShellArgs plugins}; do
        if [ ! -s "${game}/carbon/plugins/$p.cs" ]; then
          curl -fsSL --retry 3 -o "${game}/carbon/plugins/$p.cs.part" \
            "https://umod.org/plugins/$p.cs" \
            && mv "${game}/carbon/plugins/$p.cs.part" "${game}/carbon/plugins/$p.cs" \
            || echo "rust-server-update: could not download $p"
        fi
      done

      # Updated under an hour ago: a crash restart or a quick redeploy, not a
      # new day. Skip the SteamCMD verify and the Carbon download.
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

      # It goes on the command line (see start): Rust sets up RCON before it
      # runs server.cfg, so a password there came too late and RCON stayed
      # off ("RCON password is very insecure, RCON is disabled", desktop log
      # Dec 8 2026). Clear the old copy so there's one place it lives.
      rm -f ${game}/server/${identity}/cfg/server.cfg

      # Owners come from the owners list above and nowhere else: every
      # ownerid line in users.cfg is rewritten from it, so one added with
      # RCON is gone at the next start. Bans and moderators there are kept.
      # Rust reads users.cfg when it starts.
      users=${game}/server/${identity}/cfg/users.cfg
      mkdir -p "$(dirname "$users")"
      touch "$users"
      { grep -v '^ownerid ' "$users" || true; } > "$users.new"
      ${lib.concatMapStrings (o: ''
        printf 'ownerid %s "%s" "set in Nix-forge"\n' ${lib.escapeShellArg o.id} ${lib.escapeShellArg o.name} >> "$users.new"
      '') owners}
      mv "$users.new" "$users"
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
      +rcon.password "$(cat ${dir}/rcon-password)" \
      +server.secure 0 \
      +server.encryption 0 \
      +server.eac 0
  '';

  # Edits only keys that already exist in files Carbon and the plugins wrote
  # themselves, so a renamed key is left alone (and logged) instead of
  # adding junk. Three ways to run it:
  # - no argument (before each start, as the game user): edit the files.
  # - `live` (path unit, when a file changes while the game runs): edit the
  #   files, then reload over RCON only what changed. No restart.
  # - `start` (after each start): wait for the game, edit the files, reload
  #   both Carbon modules, grant the plugin permissions, log module status.
  # Carbon reads a module's config only when it loads it, and a plugin's
  # only when it loads, so a reload is what makes a changed file count.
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
      rcon
    ];
    text = ''
      mode=''${1:-files}
      started() { # the game logged "Server startup complete" in this run
        local since
        since=$(systemctl show -p ActiveEnterTimestamp --value rust-server.service)
        [ -n "$since" ] && journalctl -u rust-server.service --since "$since" \
          --no-pager -q -o cat | grep -q 'Server startup complete'
      }
      if [ "$mode" != files ] && ! systemctl -q is-active rust-server.service; then
        mode=files # nothing to reload; the next start reads the files
      fi
      if [ "$mode" = live ] && ! started; then
        mode=files # still starting; the after-start run reloads everything
      fi
      if [ "$mode" = start ]; then
        # Carbon and every plugin that loads have written their config files
        # by then. Wait for it (up to 40 minutes).
        for _ in $(seq 240); do
          if started; then break; fi
          sleep 10
        done
        sleep 30 # let the last file finish writing
      fi
      rcon() { # a failed RCON call is logged, never fatal
        rust-rcon "$1" || echo "rust-server-rates: RCON command failed: $1"
      }

      changed=() # names to reload: Carbon modules or plugins
      edit() { # $1 = module or plugin name, $2 = file, $3 = jq filter, then jq args
        local name=$1 f=$2 filter=$3 tmp
        shift 3
        tmp=$(mktemp)
        if ! jq "$@" "$filter" "$f" > "$tmp" 2>/dev/null; then
          echo "rust-server-rates: could not read $f yet"; rm -f "$tmp"; return
        fi
        if [ "$(jq -S . "$f")" != "$(jq -S . "$tmp")" ]; then
          cat "$tmp" > "$f"   # keeps the file's owner
          echo "rust-server-rates: updated $f"
          changed+=("$name")
        fi
        rm -f "$tmp"
      }
      mods=${game}/carbon/modules
      confs=${game}/carbon/configs

      # Stacks (Riley's pick, Dec 8 2026): 500,000,000 for every item that
      # stacks in vanilla Rust; anything that stacks to 1 (guns, tools,
      # clothes, armor) stays 1. Carbon's Stack Manager records each item's
      # vanilla stack size in data.json the first time it runs; that list
      # decides which items get the big stack. Until it exists, the old
      # 10000x multiplier stays. Water stays on Carbon's own blacklist.
      f=$mods/StackManager/config.json
      d=$mods/StackManager/data.json
      if [ -f "$f" ] && [ -s "$d" ] \
        && items=$(jq -c --argjson n ${toString stack} \
             '[(.Items // {}) | to_entries[] | select(.value > 1) | .value = $n] | from_entries' "$d") \
        && [ "$items" != "{}" ]; then
        edit StackManager "$f" '
          (if has("Enabled") then .Enabled = true else . end)
          | if (.Config? | type) == "object" then
              .Config as $c
              | .Config.GlobalMultiplier = 1
              | .Config.Items = ($items | with_entries(
                  select(.key as $k | ($c.Blacklist // []) | index($k) | not)))
            else . end' --argjson items "$items"
      elif [ -f "$f" ]; then
        edit StackManager "$f" '
          (if has("Enabled") then .Enabled = true else . end)
          | (if (.Config? | type) == "object" and (.Config | has("GlobalMultiplier"))
             then .Config.GlobalMultiplier = ${toString rate} else . end)'
      fi

      f=$mods/GatherManager/config.json
      [ -f "$f" ] && edit GatherManager "$f" '
        (if has("Enabled") then .Enabled = true else . end)
        | if (.Config? | type) == "object" then
            # Every entry, not only "*": Carbon ships per-item lines (seeds,
            # skulls) at 1.0 that would otherwise stay 1x.
            reduce ("Pickup", "Gather", "Quarry", "Excavator") as $k (.;
              if (.Config[$k]? | type) == "object"
              then .Config[$k] |= map_values(${toString rate}) else . end)
          else . end'

      f=$confs/CraftingController.json
      [ -f "$f" ] && edit CraftingController "$f" '
        with_entries(if (.key | startswith("Default crafting rate multiplier"))
                     then .value = 0 else . end)'

      f=$confs/BetterLoot.json
      [ -f "$f" ] && edit BetterLoot "$f" '
        (if (."Loot Configuration"? | type) == "object" then
           ."Loot Configuration" |= with_entries(
             if .key == "Loot Multiplier" or .key == "Scrap Multipler"
             then .value = ${toString rate} else . end)
         else . end)
        | (if (."General Configuration"? | type) == "object" then
             ."General Configuration" |= with_entries(
               if (.key | startswith("Blueprint Weight")) then .value = 1.0 else . end)
           else . end)'

      # BetterLoot also sets tree, ore and pickup totals ("Override Gather
      # Amounts", on by default), which beat Gather Manager: 5 wood a hit at
      # "10000x". Its "stand down" list names a GatherManager plugin, not
      # Carbon's module. Every override off and multipliers at 1, so Gather
      # Manager alone sets gather. Loot tables are in another file.
      f=${game}/carbon/data/BetterLoot/GatherRates.json
      [ -f "$f" ] && edit BetterLoot "$f" '
        walk(if type == "object" then
               with_entries(
                 if (.key | startswith("Override ")) and (.value | type) == "boolean"
                 then .value = false
                 elif .key == "Gather Multiplier" and (.value | type) == "number"
                 then .value = 1.0
                 else . end)
             else . end)'

      f=$confs/QuickSmelt.json
      [ -f "$f" ] && edit QuickSmelt "$f" '
        (if has("Use Permission") then ."Use Permission" = false else . end)
        | (if (."Speed Multipliers"? | type) == "object"
           then ."Speed Multipliers".global = ${toString rate} else . end)
        | (if (."Output Multipliers"?.global? | type) == "object"
           then ."Output Multipliers".global.global = ${toString rate} else . end)'

      # /mymini (Riley's pick, Dec 8 2026): a new minicopter every 10
      # seconds with 1000 low grade fuel in it; it decays like any other.
      f=$confs/SpawnHeli.json
      [ -f "$f" ] && edit SpawnHeli "$f" '
        if (.Minicopter? | type) == "object" then
          (if (.Minicopter."Spawn cooldowns"? | type) == "object"
           then .Minicopter."Spawn cooldowns"."Default cooldown (seconds)" = 10 else . end)
          | (if (.Minicopter.Fuel? | type) == "object"
             then .Minicopter.Fuel."Default fuel amount" = 1000 else . end)
        else . end'

      [ "$mode" = files ] && exit 0

      if [ "$mode" = start ]; then
        # Everything, so a value written while the game was starting counts.
        changed+=(GatherManager StackManager ${lib.concatStringsSep " " plugins})
      fi
      # Each name once, in a stable order.
      mapfile -t todo < <(printf '%s\n' "''${changed[@]}" | sort -u)
      for name in "''${todo[@]}"; do
        [ -n "$name" ] || continue
        case $name in
          GatherManager|StackManager)
            # Re-read the file, then switch it on if it is off.
            rcon "c.loadmodule $name"
            rcon "c.setmodule $name 1"
            ;;
          *) rcon "c.reload $name" ;;
        esac
      done
      if [ "$mode" = start ]; then
        # After the reloads, so each plugin has registered its permissions.
        # Every player is in Carbon's "default" group. Granting again is
        # harmless ("Already has that permission").
        for perm in ${lib.escapeShellArgs grants}; do
          rcon "c.grant group default $perm"
        done
        # On/off state and hook fire counts, for the journal.
        { rust-rcon 'c.modules' || true; } | grep -E 'name|GatherManager|StackManager' || true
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

  # Runs before every stop, whoever asks for it. The game doesn't save when it
  # is told to quit: both stops on Dec 28 2026 logged no save, and the next
  # start loaded the last autosave, over 9 minutes old.
  save = pkgs.writeShellApplication {
    name = "rust-server-save";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      systemd
      rcon
    ];
    text = ''
      # systemd also runs this after a crash. Then there is no game to ask.
      [ -n "''${MAINPID:-}" ] || exit 0
      logged() { # $1 = text, then journalctl arguments; this run's log only
        local text=$1
        shift
        # No grep -q: it quits early, and pipefail counts that as a failure.
        journalctl -q -o cat --no-pager "_SYSTEMD_INVOCATION_ID=$INVOCATION_ID" "$@" | grep -F "$text" >/dev/null
      }
      # A world that is still loading must not be written over the good save.
      if ! logged 'Server startup complete'; then
        echo "rust-server-save: still starting, nothing to save"
        exit 0
      fi
      since=$(date +%s)
      # The reply is dropped, so the check below sees only the game's own line.
      rust-rcon server.save >/dev/null || echo "rust-server-save: RCON did not answer"
      for _ in $(seq 60); do
        if logged 'Saving complete' --since "@$since"; then
          echo "rust-server-save: the world is on disk"
          exit 0
        fi
        sleep 1
      done
      # Never keeps the server from stopping.
      echo "rust-server-save: no finished save within a minute, stopping anyway"
    '';
  };
in
{
  options.my.gaming.rust-server = {
    enable = lib.mkEnableOption "Rust dedicated server with Carbon, 10000x, tailnet only";
    stopAfter = lib.mkOption {
      type = lib.types.ints.positive;
      default = 120; # Riley's pick, Dec 28 2026
      description = "Seconds the server stays up after Rust was last open on Minty.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Homepage card (monitoring/homepage); the number keeps its place on the page.
    my.monitoring.homepage.cards.Infra = lib.mkOrder 590 [
      # Not a web page: friends join from Rust's F1 console.
      (hp.card "Rust server" {
        icon = hp.icon "gamepad-variant";
        description = "Rust 10000x, on while Rust is open on Minty: F1, client.connect ${hp.desktopIp}:28015";
      })
    ];

    assertions = [
      {
        assertion = config.my.network.tailscale.enable;
        message = "gaming/rust-server is tailnet only and needs network/tailscale";
      }
    ]
    ++ map (o: {
      assertion = builtins.match "7656[0-9]{13}" o.id != null;
      message = "gaming/rust-server: owner ${o.name}'s id must be a SteamID64 (17 digits starting 7656)";
    }) owners;

    environment.systemPackages = [
      rcon
      mintyOpen
    ];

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
          # No wantedBy: only the clock starts it, not the boot. That also keeps
          # What's running from calling a sleeping server a problem.
          # A start that keeps failing gives up after 5 tries in 15 minutes
          # and shows as failed (the deploy check sees it), instead of looping.
          startLimitIntervalSec = 900;
          startLimitBurst = 5;
          # Wants, not Requires: a failed update still starts the installed build.
          wants = [
            "rust-server-update.service"
            "network-online.target"
            "rust-server-minty.service" # the clock, whoever started the server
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
            # Save first and wait for it; "+" is root, to read the log and
            # the RCON password. Then SIGINT, like Ctrl+C at the console.
            ExecStop = "+${lib.getExe save}";
            KillSignal = "SIGINT";
            # The game prints its command line and each +convar at start,
            # which would put the RCON password in the journal. journald
            # drops any line of this unit that names it.
            LogFilterPatterns = "~rcon\\.password";
            TimeoutStopSec = "3min";
          };
        };

        # Started by the path unit below at Minty's first sign of life, and by
        # any start of the server. Ends itself after stopping the server.
        rust-server-minty = {
          description = "Rust server: keep it running while Rust is open on Minty";
          serviceConfig = {
            ExecStart = lib.getExe mintyClock;
            Restart = "on-failure";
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
        # A config file changed while the game runs (a plugin wrote its
        # first config, or Carbon saved a module): put the values in and
        # reload what changed over RCON. Never restarts the server.
        rust-server-rates = {
          description = "Rust server: apply the rates to changed config files";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe rates} live";
            TimeoutStartSec = "10min";
          };
        };

        # After every start: wait for "Server startup complete", reload both
        # Carbon modules from their files, grant the plugin permissions and
        # log each module's on/off state and hook fire count.
        rust-server-apply = {
          description = "Rust server: reload modules and grant permissions after start";
          wantedBy = [ "rust-server.service" ];
          after = [ "rust-server.service" ];
          # Stop with the server, instead of waiting 40 minutes for a start
          # that was called off.
          partOf = [ "rust-server.service" ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe rates} start";
            # Being called off is not a failure. Without this systemd says it is
            # for a oneshot, and What's running would tell the phone.
            SuccessExitStatus = "SIGTERM 143";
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

      # Minty's file belongs to the login user, whose SSH line touches it.
      tmpfiles.settings.rust-server-minty.${mintyDir}.d = {
        user = config.my.user;
        group = "users";
        mode = "0755";
      };

      paths.rust-server-minty = {
        wantedBy = [ "multi-user.target" ];
        pathConfig.PathChanged = mintyFile;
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
