#!/usr/bin/env bash
# Makes the night copy's key for the phone tools, once, and writes the only
# thing it may do: run the phone gate, from a container on this machine.
# Needs OPENHANDS_STATE, OWNER_USER, HOST_KEY_FILE, NIGHT_UID, GATE_COMMAND.
set -euo pipefail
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
printf 'from="10.88.0.0/16",command="%s",restrict %s\n' "$GATE_COMMAND" "$(cat "$dir/key.pub")" \
  >"$OPENHANDS_STATE/ssh/$OWNER_USER.new"
chmod 0644 "$OPENHANDS_STATE/ssh/$OWNER_USER.new"
mv "$OPENHANDS_STATE/ssh/$OWNER_USER.new" "$OPENHANDS_STATE/ssh/$OWNER_USER"
