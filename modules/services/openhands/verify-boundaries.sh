#!/usr/bin/env bash
# Proves, from inside the RUNNING day and night containers, what each can and
# cannot reach. openhands-verify.service runs the deployed copy after each
# deploy (verify-run.sh; log /var/log/openhands-verify/latest.log). By hand,
# on the desktop, as root:
#   pkexec env "PATH=$PATH" bash "$PWD/modules/services/openhands/verify-boundaries.sh" [logfile]
# It changes nothing that stays except a few empty marker files it removes again.
# The log (default /var/tmp/openhands-boundaries.log, readable by everyone) is
# what goes in the pull request. Exit status is 1 if any check failed.
set -uo pipefail
run="${CONTAINER:-podman}"
log="${1:-/var/tmp/openhands-boundaries.log}"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The day copy's phone tools server, by the name configure.py saves it under,
# so a rename there cannot leave this check behind (test_verify_boundaries.py).
phone_server="$(sed -nE 's/^PHONE_SERVER = "([^"]+)".*/\1/p' "$script_dir/configure.py")"
# nft as openhands-wall.service runs it: under pkexec the PATH is the user's,
# which has no nft.
nft_bin="$(command -v nft 2>/dev/null ||
  systemctl show -p ExecStart --value openhands-wall.service 2>/dev/null | grep -o '/nix/store/[^ ;]*/bin/nft' | head -n 1)"
owner="${OWNER_USER:-rileyt}"
# The machines the walls are checked against (tailnet addresses, `tailscale status`).
pi=100.96.188.54
minty=100.117.150.108
desktop_tailnet="$(tailscale ip -4 2>/dev/null | head -n 1)"
: "${desktop_tailnet:=100.84.132.3}"
router="$(ip route show default | awk '{print $3; exit}')"
desktop_lan="$(ip -4 -o addr show scope global | awk '$2 !~ /tailscale|podman|br-|veth/ {sub("/.*","",$4); print $4; exit}')"
searx=https://nixos.taile9f484.ts.net:8888/healthz
crawl=https://nixos.taile9f484.ts.net:11235/health
polystrata=https://rileys-minty.taile9f484.ts.net:8090/health
ouid="$(id -u "$owner")" ogid="$(id -g "$owner")"

exec > >(tee "$log") 2>&1
pass=0 failed=0
ok() { printf 'ok    [%s] %s\n' "$1" "$2"; pass=$((pass + 1)); }
no() { printf 'FAIL  [%s] %s\n' "$1" "$2"; failed=$((failed + 1)); }
note() { printf 'note  [%s] %s\n' "$1" "$2"; }
x() { "$run" exec "openhands-$1" sh -c "$2" 2>&1; }
# net_of <container copy> <Gateway|IPAddress> <network copy>: a field of that container's network.
net_of() { "$run" inspect "openhands-$1" --format "{{(index .NetworkSettings.Networks \"openhands-$3\").$2}}" 2>/dev/null; }

# connect <copy> <ip> <port>: 0 if a TCP connection is made, within 6 seconds.
connect() { "$run" exec "openhands-$1" timeout 6 bash -c "exec 3<>/dev/tcp/$2/$3" >/dev/null 2>&1; }
must_connect() { if connect "$1" "$2" "$3"; then ok "$1" "reaches $2:$3 ($4)"; else no "$1" "cannot reach $2:$3 ($4), but must"; fi; }
must_not_connect() { if connect "$1" "$2" "$3"; then no "$1" "reaches $2:$3 ($4), but must not"; else ok "$1" "blocked: $2:$3 ($4)"; fi; }
http() { x "$1" "curl -sS -m 15 -o /dev/null -w '%{http_code}' '$2' 2>/dev/null; true"; }

echo "== host: $(date -Is)  walls: $(systemctl is-active openhands-wall.service)  tailnet check: $(systemctl is-failed openhands-tailnet-check.service)"
"$run" network ls --format '{{.Name}} {{.NetworkInterface}}' 2>/dev/null | grep -E '^openhands' || true
if "$run" network exists openhands 2>/dev/null; then note host "the old shared network 'openhands' still exists (the night copy was on it; it goes at the night's next start)"; fi
"$run" ps --format '{{.Names}} {{.Status}}' --filter name=openhands-
if [[ -n "$nft_bin" ]]; then
  "$nft_bin" list table inet openhands_wall 2>&1 | head -40
else
  note host "nft is not on PATH or in openhands-wall.service, so the wall rules are not printed"
fi

for copy in day night; do
  echo
  echo "================ $copy copy ================"
  "$run" container exists "openhands-$copy" || { no "$copy" "container openhands-$copy is not running"; continue; }

  echo "-- what it can reach"
  c="$(http "$copy" https://github.com)"; [[ "$c" =~ ^(200|301|302)$ ]] && ok "$copy" "GitHub answers ($c)" || no "$copy" "GitHub gave '$c'"
  c="$(http "$copy" https://api.github.com)"; [[ "$c" == 200 ]] && ok "$copy" "GitHub API answers ($c)" || no "$copy" "GitHub API gave '$c'"
  c="$(http "$copy" https://example.com)"; [[ "$c" == 200 ]] && ok "$copy" "general internet answers ($c)" || no "$copy" "example.com gave '$c'"
  c="$(http "$copy" "$polystrata")"; [[ "$c" =~ ^[2-4][0-9][0-9]$ ]] && ok "$copy" "PolyStrata on Minty answers ($c)" || no "$copy" "PolyStrata gave '$c'"
  c="$(http "$copy" "$searx")"; [[ "$c" == 200 ]] && ok "$copy" "SearXNG answers ($c)" || no "$copy" "SearXNG gave '$c'"
  c="$(http "$copy" "$crawl")"; [[ "$c" == 200 ]] && ok "$copy" "Crawl4AI answers ($c)" || no "$copy" "Crawl4AI gave '$c'"

  echo "-- what it cannot reach"
  must_not_connect "$copy" "$pi" 22 "another tailnet machine (the Pi)"
  must_not_connect "$copy" "$pi" 80 "another tailnet machine (the Pi)"
  must_not_connect "$copy" "$minty" 22 "Minty, any port but PolyStrata's"
  must_not_connect "$copy" "$desktop_tailnet" 22 "the desktop's ssh, by its tailnet address"
  must_not_connect "$copy" "$desktop_tailnet" 8100 "another desktop port (the day page)"
  must_not_connect "$copy" "$desktop_tailnet" 3010 "another desktop port (Homepage)"
  gw="$(net_of "$copy" Gateway "$copy")"
  must_not_connect "$copy" "$gw" 8888 "SearXNG by its own bridge address (only the tailnet address is a door)"
  must_not_connect "$copy" "$gw" 9100 "another desktop port by its own bridge address"
  must_not_connect "$copy" "$desktop_tailnet" 8101 "the night page by the desktop's tailnet address"
  [[ -n "$router" ]] && must_not_connect "$copy" "$router" 80 "the router (LAN)"
  [[ -n "$desktop_lan" ]] && must_not_connect "$copy" "$desktop_lan" 22 "the desktop by its LAN address"

  echo "-- the other copy (each copy has its own network)"
  other=night; [[ "$copy" == night ]] && other=day
  nets="$("$run" inspect "openhands-$copy" --format '{{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}')"
  [[ "$nets" == "openhands-$copy " ]] && ok "$copy" "is on exactly one network, openhands-$copy" || no "$copy" "is on these networks: $nets"
  other_ip="$(net_of "$other" IPAddress "$other")"; other_gw="$(net_of "$other" Gateway "$other")"
  if [[ -n "$other_ip" ]]; then
    must_not_connect "$copy" "$other_ip" 8000 "the $other copy's agent server"
    must_not_connect "$copy" "$other_ip" 22 "the $other copy, any port"
    must_not_connect "$copy" "$other_gw" 22 "the $other copy's bridge address (ssh to the host)"
    must_not_connect "$copy" "$other_gw" 53 "the $other copy's DNS"
    c="$(x "$copy" "curl -sS -m 6 -o /dev/null -w '%{http_code}' http://$other_ip:8000/ 2>/dev/null; true")"
    [[ "$c" == 000 ]] && ok "$copy" "an HTTP request to the $other copy's agent server gets no answer" || no "$copy" "the $other copy's agent server answered with $c"
  else
    no "$copy" "could not find the $other copy's address (is it running?)"
  fi

  echo "-- the phone tools"
  out="$(x "$copy" 'phone-tools devices'; echo "rc=$?")"
  if [[ "$out" == *"rc=0"* ]]; then ok "$copy" "phone-tools devices (a harmless gate command) runs"; else no "$copy" "phone-tools devices failed: $out"; fi
  out="$(x "$copy" 'ssh phone-host id; echo "rc=$?"')"
  if [[ "$out" != *"uid="* && "$out" != *"rc=0"* ]]; then ok "$copy" "a command that is not the gate's is refused over the phone key"; else no "$copy" "the phone key ran 'id': $out"; fi
  out="$(x "$copy" 'ssh phone-host cat /etc/passwd; echo "rc=$?"')"
  if [[ "$out" != *"root:"* ]]; then ok "$copy" "the phone key cannot read files on the desktop"; else no "$copy" "the phone key read /etc/passwd"; fi
  out="$(x "$copy" 'ssh phone-host maestro test x; echo "rc=$?"')"
  if [[ "$out" != *"rc=0"* ]]; then ok "$copy" "maestro is refused (no Maestro for either copy)"; else no "$copy" "maestro ran: $out"; fi
  [[ "$(x "$copy" 'test -r /run/phone/key && echo readable')" == readable ]] && ok "$copy" "the shared phone key is readable inside" || no "$copy" "the phone key is not readable inside"
  out="$(x "$copy" 'touch /run/phone/x 2>&1; echo rc=$?')"; [[ "$out" != *"rc=0"* ]] && ok "$copy" "the phone key folder is read-only" || no "$copy" "the phone key folder is writable"

  echo "-- files: only the doors"
  out="$(x "$copy" 'ls /home/rileyt 2>&1; echo rc=$?')"; [[ "$out" != *"rc=0"* ]] && ok "$copy" "/home/$owner is not there" || no "$copy" "/home/$owner is readable: $out"
  out="$(x "$copy" 'cat /home/rileyt/.ssh/id_ed25519 2>&1 | head -c 40; ls /var/lib/openhands 2>&1; echo rc=$?')"
  [[ "$out" != *"PRIVATE"* && "$out" != *"github-write.token"* ]] && ok "$copy" "no ssh key and no /var/lib/openhands" || no "$copy" "host secrets are visible: $out"
  echo "   mounts the container has (everything that comes from this desktop):"
  x "$copy" "grep -vE ' (proc|sysfs|tmpfs|devpts|mqueue|cgroup2?|overlay|devtmpfs) ' /proc/self/mountinfo | awk '{print \"   \" \$5, \$4}' | sort -u" | head -20

  echo "-- sudo and who files belong to"
  [[ "$(x "$copy" 'sudo -n id -u')" == 0 ]] && ok "$copy" "sudo works inside (root inside)" || no "$copy" "sudo does not work: $(x "$copy" 'sudo -n id -u')"
  map="$(x "$copy" "awk 'NR==1 {print \$2}' /proc/self/uid_map")"
  if [[ "$map" =~ ^[0-9]+$ && "$map" -ge 2147483647 ]]; then ok "$copy" "container root is host uid $map: an unused unprivileged number"; else no "$copy" "container root maps to host uid '$map' (--userns=auto not in effect?)"; fi
  top="$("$run" top "openhands-$copy" huser 2>/dev/null | tail -n +2 | sort -u | tr '\n' ' ')"
  note "$copy" "host users of its processes: $top"
  if [[ "$copy" == day ]]; then want_projects="$ouid:$ogid"; else want_projects="10001:10001"; fi
  for pair in "/projects:$want_projects" "/knowledge-base:$ouid:$ogid"; do
    dir="${pair%%:*}"; want="${pair#*:}"
    host="$("$run" inspect "openhands-$copy" --format "{{range .Mounts}}{{if eq .Destination \"$dir\"}}{{.Source}}{{end}}{{end}}")"
    marker=".boundary-test-$copy-$$"
    out="$(x "$copy" "touch $dir/$marker 2>&1; echo rc=\$?")"
    got="$(stat -c '%u:%g' "$host/$marker" 2>/dev/null)"
    if [[ "$out" == *"rc=0"* && "$got" == "$want" ]]; then ok "$copy" "the agent's file in $dir lands owned by $got ($host)"; else no "$copy" "file in $dir: $out; owner on disk '$got', wanted $want"; fi
    rm -f "$host/$marker"
    out="$(x "$copy" "sudo touch $dir/$marker-root 2>&1; echo rc=\$?")"
    got="$(stat -c '%u:%g' "$host/$marker-root" 2>/dev/null)"
    if [[ -z "$got" ]]; then note "$copy" "a file written by root inside $dir is REFUSED (not created): ${out//$'\n'/ }"
    elif [[ "$got" == "$want" ]]; then ok "$copy" "a file written by root inside $dir lands owned by $got"
    else no "$copy" "a file written by root inside $dir is owned by $got on disk (wanted $want)"; fi
    rm -f "$host/$marker-root"
  done

  echo "-- read-only repo copies"
  for repo in Nix-forge Cassini; do
    out="$(x "$copy" "git -C /repos/$repo log -1 --format='%h %cI %s'; echo rc=\$?")"; echo "   $repo: ${out//$'\n'/ }"
    # git itself must work on the copy (a mapped-owner or safe.directory problem shows up here, not in ls)
    [[ "$out" == *"rc=0" && "$out" != *fatal* ]] && ok "$copy" "git reads /repos/$repo" || no "$copy" "git cannot read /repos/$repo: $out"
  done
  out="$(x "$copy" 'touch /repos/x 2>&1; echo rc=$?')"; [[ "$out" != *"rc=0"* ]] && ok "$copy" "/repos is read-only" || no "$copy" "/repos is writable"
  last="$(systemctl show openhands-repo-copies.service -p ExecMainExitTimestamp --value)"
  note "$copy" "last refresh by the timer: $last"

  echo "-- GitHub"
  if [[ "$copy" == day ]]; then
    [[ -n "$(x day 'printenv GH_TOKEN')" ]] && ok day "has the read-only GH_TOKEN" || no day "no GH_TOKEN"
    out="$(x day 'git ls-remote https://github.com/riley1802/Nix-forge HEAD 2>&1 | head -1')"
    here="$(x day 'git -C /repos/Nix-forge rev-parse HEAD')"
    [[ "$out" == "$here"* ]] && ok day "its repo copy is current with GitHub ($here)" || note day "repo copy $here, GitHub says '${out%%[[:space:]]*}' (a push in the last 10 minutes is normal)"
  else
    [[ -z "$(x night 'printenv GH_TOKEN GITHUB_TOKEN')" ]] && ok night "no GitHub token inside" || no night "a GitHub token is inside"
  fi

  echo "-- settings"
  if [[ "$copy" == day ]]; then
    out="$(x day "python3 -I -c \"
import json,os,urllib.request
r=urllib.request.Request('http://127.0.0.1:8000/api/settings',headers={'X-Session-API-Key':os.environ['LOCAL_BACKEND_API_KEY']})
d=json.load(urllib.request.urlopen(r))
c=d['conversation_settings']
p=(d['agent_settings'].get('mcp_config') or {}).get('$phone_server') or {}
print(c['confirmation_mode'], c['security_analyzer'], bool(p) and p.get('enabled', True) is True)\"")"
    [[ "$out" == "False none True" ]] && ok day "never asks (confirmation_mode off, security analyzer none); phone tools '$phone_server' registered and enabled" || no day "settings read '$out' (wanted: False none True; phone tools server '${phone_server:-unknown: no PHONE_SERVER in configure.py}' present and enabled)"
  fi
done

echo
echo "================ summary ================"
echo "passed: $pass   failed: $failed"
chmod 644 "$log"
((failed == 0))
