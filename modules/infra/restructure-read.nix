# One-time read for the restructure: Uptime Kuma's monitors and the n8n workflows that use the status tools' ports. Temporary.
# Runs once per boot, and on the deploy that adds it. Read-only: it copies
# the two SQLite databases into a private temp folder and reads the copies.
# The report goes to ~/restructure-live-read.txt, written as the user, mode
# 0600. The journal only gets counts, never names or addresses (this repo
# and its Actions logs are public). Removed again by the restructure's
# stage 1 pull request (docs/agents/restructure-plan.md).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.infra.restructure-read;
  inherit (config.my) user;
  home = config.users.users.${user}.home;
  report = "${home}/restructure-live-read.txt";
  # Ports of the tools stage 1 cuts: Prometheus, Loki, nixctl-bridge,
  # Grafana, Uptime Kuma, Portainer (http and https).
  ports = "9090|3100|8094|3000|3001|9000|9443";
in
{
  options.my.infra.restructure-read.enable =
    lib.mkEnableOption "one-time read of Kuma's monitors and n8n's port users, for the restructure";

  config = lib.mkIf cfg.enable {
    systemd.services.restructure-read = {
      description = "Restructure: one-time read of Kuma's monitors and n8n's port users";
      wantedBy = [ "multi-user.target" ];
      after = [
        "uptime-kuma.service"
        "n8n.service"
      ];
      path = with pkgs; [
        coreutils
        gnugrep
        gnused
        gawk
        sqlite
        util-linux
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        PrivateTmp = true;
        PrivateNetwork = true;
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ReadWritePaths = [ home ];
      };
      script = ''
        set -euo pipefail
        # Refuse, and change nothing, if the home folder isn't what it should be.
        if [ ! -d ${home} ] || [ -L ${home} ] || [ "$(stat -c %U ${home})" != ${user} ]; then
          echo "refusing: ${home} is not ${user}'s own folder"
          exit 1
        fi
        work=$(mktemp -d)
        # Copies, so the live databases are never opened. -wal and -shm
        # hold writes not yet merged into the main file.
        copy() { for f in "$1" "$1-wal" "$1-shm"; do [ -e "$f" ] && cp "$f" "$work/$2$(basename "$f" | sed "s/^[^-]*//")"; done; true; }
        q() { sqlite3 -readonly -separator '	' "file:$work/$1?mode=ro" "$2" || echo "(could not read: query failed)"; }

        kuma=/var/lib/uptime-kuma
        n8n=/var/lib/n8n/.n8n/database.sqlite
        monitors=0
        hits=0
        {
          echo "Restructure live read, $(date -Is). Private: do not paste into GitHub."
          echo
          echo "== Uptime Kuma monitors (id, name, active, type, target, parent id)"
          if [ -f $kuma/db-config.json ] && grep -qi mariadb $kuma/db-config.json; then
            echo "Kuma uses MariaDB, not SQLite; not read."
          elif [ -f $kuma/kuma.db ]; then
            copy $kuma/kuma.db kuma.db
            q kuma.db "SELECT id, name, active, type,
                         COALESCE(NULLIF(url, '''), NULLIF(hostname, ''') || COALESCE(':' || port, '''), '''),
                         COALESCE(parent, ''')
                       FROM monitor ORDER BY id;"
            echo
            echo "== Kuma: where each monitor sends alerts (monitor, notification name, notification type)"
            q kuma.db "SELECT m.name, n.name, json_extract(n.config, '$.type')
                       FROM monitor_notification mn
                       JOIN monitor m ON m.id = mn.monitor_id
                       JOIN notification n ON n.id = mn.notification_id
                       ORDER BY m.name;"
            monitors=$(q kuma.db "SELECT count(*) FROM monitor;")
          else
            echo "No kuma.db in $kuma."
          fi
          echo
          echo "== n8n nodes that mention ports ${ports} (workflow, active, node, node type, ports)"
          if [ -f $n8n ]; then
            copy $n8n n8n.sqlite
            # One line per node; only names and types are printed, never
            # node parameters (they can hold tokens).
            q n8n.sqlite "SELECT w.name, w.active, json_extract(n.value, '$.name'), json_extract(n.value, '$.type'),
                                replace(replace(n.value, char(10), ' '), char(9), ' ')
                          FROM workflow_entity w, json_each(w.nodes) n ORDER BY w.name;" |
              awk -F '\t' '{
                line = $5; found = ""
                while (match(line, /:(${ports})([^0-9]|$)/)) {
                  p = substr(line, RSTART + 1, RLENGTH - 1); sub(/[^0-9].*$/, "", p)
                  if (index(" " found " ", " " p " ") == 0) found = found (found == "" ? "" : " ") p
                  line = substr(line, RSTART + RLENGTH)
                }
                if (found != "") print $1 "\t" $2 "\t" $3 "\t" $4 "\t" found
              }' > "$work/hits"
            cat "$work/hits"
            hits=$(wc -l < "$work/hits")
            [ "$hits" -gt 0 ] || echo "(none)"
          else
            echo "No n8n database at $n8n."
          fi
        } > "$work/report"
        # Written as the user, so a link in the home folder can't point a
        # root write somewhere else.
        runuser -u ${user} -- ${pkgs.bash}/bin/sh -c 'umask 077; cat > "$1"' _ ${report} < "$work/report"
        rm -rf "$work"
        echo "wrote ${report}: $monitors Kuma monitors, $hits n8n nodes mention those ports"
      '';
    };
  };
}
