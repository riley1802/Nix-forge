# One-time desktop cleanup Riley asked for (Dec 2, 2026): "delete the old
# jarvis folder and clean up the llama-servers". Each job runs once at the
# next deploy, writes everything it sees and does to the journal, and leaves
# a stamp in /var/lib/nix-forge-once so it never runs again. A job whose
# safety check fails changes nothing and exits cleanly; it is tried again
# at the next boot. This file is removed again once both have run.
#
# 1. stop-gemma-8085: stops the llama-server on port 8085 that serves
#    /home/rileyt/models/gemma-4-E2B-it-Q4_K_M.gguf. It was started by hand
#    for the Gemma image tests, is not run by Nix-forge, and was idle with
#    no clients on Dec 2. It is left running if a client is connected. It
#    also logs every GPU process (pid, unit, command) without touching any,
#    to name a small unknown one on the RTX 3050.
# 2. delete-old-voice: deletes /var/lib/jarvis-voice (5.9 GB): the Python
#    setup and logs of the first voice attempt, which crashed on start on
#    Dec 1. The voice now lives in /var/lib/jarvis-voice-tts. Deleted only
#    if it is still a real folder, the voice unit does not use it, and no
#    process has a file in it open.
{ lib, pkgs, ... }:
let
  stampDir = "/var/lib/nix-forge-once";
  tools = [
    pkgs.coreutils
    pkgs.gnugrep
    pkgs.gnused
    pkgs.gawk
    pkgs.findutils
    pkgs.procps
    pkgs.iproute2
    pkgs.systemd
  ];

  once = name: description: text: {
    inherit description;
    wantedBy = [ "multi-user.target" ];
    # Runs once per boot at most, and not again on later deploys.
    restartIfChanged = false;
    unitConfig.ConditionPathExists = "!${stampDir}/${name}";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = lib.getExe (
        pkgs.writeShellApplication {
          name = "cleanup-${name}";
          runtimeInputs = tools;
          text = ''
            say() { echo "cleanup-${name}: $*"; }
            ${text}
            install -d -m 0755 ${stampDir}
            date -u > ${stampDir}/${name}
          '';
        }
      );
    };
  };

  stopGemma = ''
    say "GPU processes now:"
    for p in $(/run/current-system/sw/bin/nvidia-smi --query-compute-apps=pid --format=csv,noheader 2>/dev/null | sort -un); do
      [[ -r /proc/$p/cmdline ]] || { say "  pid $p: gone"; continue; }
      say "  pid $p user=$(ps -o user= -p "$p" | tr -d ' ' || true) started=$(ps -o lstart= -p "$p" || true)"
      say "    cgroup: $(sed -n 's#^0::##p' "/proc/$p/cgroup" || true)"
      say "    cmd: $(tr '\0' ' ' < "/proc/$p/cmdline" | cut -c1-400 || true)"
    done

    pids=()
    for p in $(pgrep -x llama-server || true); do
      cmd="$(tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null || true)"
      if [[ "$cmd" == *"--port 8085"* && "$cmd" == *"gemma-4-E2B-it-Q4_K_M.gguf"* ]]; then
        pids+=("$p")
        say "found pid $p: $(echo "$cmd" | cut -c1-400)"
        ppid="$(ps -o ppid= -p "$p" | tr -d ' ' || true)"
        say "  parent $ppid: $(ps -o args= -p "$ppid" | cut -c1-300 || true)"
      fi
    done
    if (( ''${#pids[@]} == 0 )); then
      say "no Gemma 4 E2B server on port 8085; nothing to stop"
    else
      clients="$(ss -Htn state established '( sport = :8085 )' | wc -l)"
      if (( clients > 0 )); then
        say "$clients client(s) connected to 8085; left running"
        ss -Htnp state established '( sport = :8085 )' || true
        exit 0
      fi
      kill -TERM "''${pids[@]}" || true
      for _ in $(seq 15); do
        alive=0
        for p in "''${pids[@]}"; do kill -0 "$p" 2>/dev/null && alive=1; done
        (( alive )) || break
        sleep 1
      done
      for p in "''${pids[@]}"; do
        if kill -0 "$p" 2>/dev/null; then
          say "pid $p ignored SIGTERM; sending SIGKILL"
          kill -KILL "$p" || true
        fi
      done
      sleep 5
      if ss -Hltn '( sport = :8085 )' | grep -q .; then
        say "something listens on 8085 again (restarted?):"
        ss -Hltnp '( sport = :8085 )' || true
      else
        say "stopped; nothing listens on 8085"
      fi
    fi
  '';

  deleteOldVoice = ''
    dir=/var/lib/jarvis-voice
    if [[ ! -e "$dir" ]]; then
      say "$dir is already gone"
    elif [[ -L "$dir" || ! -d "$dir" ]]; then
      say "$dir is not a plain folder ($(stat -c %F "$dir")); left alone"
      exit 0
    else
      sd="$(systemctl show -p StateDirectory --value jarvis-voice.service)"
      if [[ " $sd " == *" jarvis-voice "* ]]; then
        say "jarvis-voice.service still uses StateDirectory=jarvis-voice; left alone"
        exit 0
      fi
      users="$( {
        grep -l -F "$dir/" /proc/[0-9]*/maps
        find /proc/[0-9]*/fd -maxdepth 1 -lname "$dir/*"
        find /proc/[0-9]*/cwd -maxdepth 0 \( -lname "$dir" -o -lname "$dir/*" \)
      } 2>/dev/null || true)"
      if grep -q . <<< "$users"; then
        say "files in $dir are in use; left alone:"
        echo "$users" | grep . | head -20
        exit 0
      fi
      say "deleting $dir: $(du -sh "$dir" | cut -f1), owner $(stat -c %U:%G "$dir")"
      ls -la "$dir"
      rm -rf --one-file-system -- "$dir"
      if [[ -e "$dir" ]]; then
        say "$dir still exists after rm"
        exit 1
      fi
      say "deleted; root now has $(df -h --output=avail / | tail -1 | tr -d ' ') free"
    fi
  '';
in
{
  systemd.services.cleanup-stop-gemma-8085 =
    once "stop-gemma-8085" "One-time: stop the hand-started Gemma 4 E2B server on 8085"
      stopGemma;
  systemd.services.cleanup-delete-old-voice =
    once "delete-old-voice" "One-time: delete the old voice folder /var/lib/jarvis-voice"
      deleteOldVoice;
}
