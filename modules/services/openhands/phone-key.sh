#!/usr/bin/env bash
# Makes the key for the phone tools, once (both copies use it, read-only), and
# writes the only thing it may do: run the phone gate, from the OpenHands
# containers' network on this machine.
# Needs OPENHANDS_STATE, OWNER_USER, HOST_KEY_FILE, NIGHT_UID, GATE_COMMAND,
# CONTAINER_NET (the containers' subnet).
set -euo pipefail
: "${CONTAINER_NET:?CONTAINER_NET: the subnet the OpenHands containers are on}"
dir="$OPENHANDS_STATE/night/phone" # mounted read-only into the night copy
install -d -m 0755 "$OPENHANDS_STATE/night" "$dir" "$OPENHANDS_STATE/ssh"

if [[ ! -s "$dir/key" ]]; then
  rm -f "$dir/key.new" "$dir/key.new.pub"
  ssh-keygen -q -t ed25519 -N "" -C openhands-night-phone -f "$dir/key.new"
  mv "$dir/key.new.pub" "$dir/key.pub"
  mv "$dir/key.new" "$dir/key"
fi
chown "$NIGHT_UID" "$dir/key"
chmod 0400 "$dir/key"
chmod 0644 "$dir/key.pub"

read -r type host_key _ <"$HOST_KEY_FILE"
echo "host.containers.internal $type $host_key" >"$dir/known_hosts"
chmod 0644 "$dir/known_hosts"

# sshd reads this beside the usual authorized_keys (openhands.nix).
printf 'from="%s",command="%s",restrict %s\n' "$CONTAINER_NET" "$GATE_COMMAND" "$(cat "$dir/key.pub")" \
  >"$OPENHANDS_STATE/ssh/$OWNER_USER.new"
chmod 0644 "$OPENHANDS_STATE/ssh/$OWNER_USER.new"
mv "$OPENHANDS_STATE/ssh/$OWNER_USER.new" "$OPENHANDS_STATE/ssh/$OWNER_USER"
