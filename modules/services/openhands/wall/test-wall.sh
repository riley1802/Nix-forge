#!/usr/bin/env bash
# Tries the network wall's rules (wall.nft.in) in a throwaway network lab, as a
# normal user: no root, nothing on the real network changes.
#   bash modules/services/openhands/wall/test-wall.sh
# Needs nft, ip, python3, unshare on the PATH, for example:
#   nix shell nixpkgs#nftables nixpkgs#iproute2 nixpkgs#python3 nixpkgs#util-linux -c bash wall/test-wall.sh
#
# The lab has three network namespaces: HOST (the desktop; holds the rules and
# the services on its own addresses), CT (an OpenHands container on the bridge
# podman-oh) and WORLD (everything else: the LAN, the tailnet, the internet).
# Each target is tried from CT; the table in the script says what must happen.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
if [[ "${1:-}" != "--inside" ]]; then
  exec unshare --user --map-root-user --net --mount bash "$0" --inside
fi

bridge=podman-oh gateway=10.90.0.1 ct_ip=10.90.0.2
minty=100.117.150.108 desktop=100.84.132.3
pids=()
trap 'kill "${pids[@]}" 2>/dev/null || true' EXIT

# --- the lab ---
ip link set lo up
ip link add "$bridge" type bridge
ip addr add "$gateway/24" dev "$bridge"
ip link set "$bridge" up
unshare --net sleep 600 &
ct=$!
pids+=("$ct")
unshare --net sleep 600 &
world=$!
pids+=("$world")
sleep 0.5
# CT <-> bridge
ip link add vethh type veth peer name vethc
ip link set vethh master "$bridge" up
ip link set vethc netns "$ct"
nsenter -t "$ct" -n sh -c "ip link set lo up; ip addr add $ct_ip/24 dev vethc; ip link set vethc up; ip route add default via $gateway"
# HOST <-> WORLD
ip link add vethw type veth peer name vethx
ip addr add 192.0.2.1/30 dev vethw
ip link set vethw up
ip link set vethx netns "$world"
world_addrs=(192.168.50.5 100.96.188.54 "$minty" 8.8.8.8 10.1.2.3 172.20.0.5)
nsenter -t "$world" -n sh -c "ip link set lo up; ip addr add 192.0.2.2/30 dev vethx; ip link set vethx up; ip route add default via 192.0.2.1; ip link add w0 type dummy; ip link set w0 up"
for a in "${world_addrs[@]}"; do
  nsenter -t "$world" -n ip addr add "$a/32" dev w0
  ip route add "$a/32" via 192.0.2.2
done
# the desktop's own tailnet address
ip link add t0 type dummy
ip addr add "$desktop/32" dev t0
ip link set t0 up
sysctl -q -w net.ipv4.ip_forward=1 net.ipv4.conf.all.rp_filter=0 net.ipv4.conf.default.rp_filter=0

listen() { # netns-pid addr port
  nsenter -t "$1" -n python3 -c '
import socket, sys, time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind((sys.argv[1], int(sys.argv[2]))); s.listen(16)
while True:
    c, _ = s.accept(); c.close()' "$2" "$3" &
  pids+=("$!")
}
host_pid=$$
for port in 22 53 8888 11235 9999; do listen "$host_pid" "$gateway" "$port"; listen "$host_pid" "$desktop" "$port"; done
listen "$world" 192.168.50.5 80
listen "$world" 100.96.188.54 22
listen "$world" "$minty" 8090
listen "$world" "$minty" 22
listen "$world" 8.8.8.8 443
listen "$world" 8.8.8.8 80
listen "$world" 10.1.2.3 80
listen "$world" 172.20.0.5 80
sleep 1

# --- the rules ---
if [[ -n "${WALL_RULES:-}" ]]; then
  cp "$WALL_RULES" /tmp/wall.nft
else
  BRIDGE=$bridge GATEWAY=$gateway MINTY_IP=$minty MINTY_PORT=8090 DESKTOP_IP=$desktop HOST_PORTS="8888, 11235" \
    BLOCKED="100.64.0.0/10, 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16" \
    bash "$here/make-wall.sh" "$here/wall.nft.in" >/tmp/wall.nft
fi
nft -f /tmp/wall.nft

# --- what must happen ---
try() { # ip port -> open | blocked
  nsenter -t "$ct" -n python3 -c '
import socket, sys
try:
    socket.create_connection((sys.argv[1], int(sys.argv[2])), timeout=3).close(); print("open")
except Exception:
    print("blocked")' "$1" "$2"
}
fail=0
expect() { # open|blocked ip port why
  got="$(try "$2" "$3")"
  if [[ "$got" == "$1" ]]; then printf 'ok    %-8s %s:%s  (%s)\n' "$got" "$2" "$3" "$4"
  else printf 'FAIL  %-8s %s:%s  wanted %s  (%s)\n' "$got" "$2" "$3" "$1" "$4"; fail=1; fi
}
expect open    8.8.8.8 443            "internet (github.com and the rest)"
expect open    8.8.8.8 80             "internet"
expect open    "$minty" 8090          "PolyStrata on Minty"
expect open    "$desktop" 8888        "SearXNG, through the desktop's tailnet address"
expect open    "$desktop" 11235       "Crawl4AI, through the desktop's tailnet address"
expect open    "$gateway" 22          "the phone gate: ssh to the host on the bridge"
expect open    "$gateway" 53          "the bridge's own DNS"
expect blocked 192.168.50.5 80        "a machine on the LAN"
expect blocked 100.96.188.54 22       "another tailnet machine (the Pi)"
expect blocked "$minty" 22            "Minty, any port but 8090"
expect blocked 10.1.2.3 80            "10.0.0.0/8"
expect blocked 172.20.0.5 80          "172.16.0.0/12"
expect blocked "$desktop" 9999        "another port of the desktop, by its tailnet address"
expect blocked "$desktop" 22          "ssh to the desktop by its tailnet address"
expect blocked "$gateway" 8888        "SearXNG by the bridge address (only the tailnet address is a door)"
expect blocked "$gateway" 9999        "another port of the desktop, by the bridge address"
((fail)) && { echo "test-wall: FAILED" >&2; exit 1; }
echo "test-wall: every door and every wall behaves"
