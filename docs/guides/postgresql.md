# PostgreSQL (the shared database server)

**Device:** NixOS desktop (`nixos`) · **Modules:** `modules/services/freshrss.nix`, `modules/services/jarvis-hub/jarvis-hub.nix` (and the NixOS Immich module through `modules/services/immich.nix`) · **Last checked:** 2026-12-06

One PostgreSQL server holds the databases of Immich, FreshRSS and the Cassini hub. There is no separate Postgres module: each of those modules turns the same server on and adds its own database and role.

## At a glance
| | |
|---|---|
| Address | none (local only, no tailnet route) |
| Local port | socket folder `/run/postgresql` (what every app here uses); TCP 5432 on loopback is the NixOS default, not set in this repo |
| Unit | `postgresql.service`, `postgresql-setup.service` (makes databases and roles), both part of `postgresql.target` |
| Config | `services.postgresql` blocks in `modules/services/freshrss.nix` and `modules/services/jarvis-hub/jarvis-hub.nix`; Immich's comes from the NixOS Immich module |
| Data | the NixOS module's default data folder under `/var/lib/postgresql` on the root disk (version folder not set in this repo) |
| Secrets | none. Every app signs in with peer auth (its Linux user name is its database role), so there are no database passwords |

## How it's set up
Sources: `modules/services/freshrss.nix`, `modules/services/jarvis-hub/jarvis-hub.nix`, `modules/services/immich.nix`, `modules/infra/backup.nix`, `README.md` (Immich and Backups sections), `modules/services/nod.nix`.

Databases in it:

| Database | Role (owner) | Used by | Where it's declared |
|---|---|---|---|
| `freshrss` | `freshrss` | [FreshRSS](freshrss.md) | `modules/services/freshrss.nix` (`ensureDatabases`, `ensureUsers` with `ensureDBOwnership`) |
| `jarvis` | `jarvis` | [Cassini hub](jarvis-hub.md) (`jarvis-hub.service`, DSN `postgresql:///jarvis?host=/run/postgresql`) | `modules/services/jarvis-hub/jarvis-hub.nix` |
| Immich's database | Immich's role | [Immich](immich.md) | the NixOS Immich module's own defaults; its name is not written in this repo (the list command below shows it) |

- Connections: apps connect over the socket folder `/run/postgresql` as their own system user (`freshrss`, `jarvis`, Immich's user). Postgres's peer auth lets a Linux user in as the database role with the same name. No passwords.
- Version and data folder: not set in this repo, so they follow nixos-26.05's defaults. `psql --version` shows the version.
- `postgresql-setup.service` creates the databases and roles. **Any change to a module's `ensureDatabases` or `ensureUsers` restarts Postgres, and Immich and the Cassini hub with it, for a few seconds** on that deploy (seen on Dec 2 2026). Say so before merging such a change.
- A second tablespace, `cassini_index`, lives on `/data/postgres-index` for the search-index tables ([Cassini's /data layout](cassini-data.md)). Everything else, including every table above, is in the default tablespace on the root disk.
- Not in this server: [Nod](nod.md) has its own Postgres 17 container inside its stack. Vaultwarden uses SQLite.
- Backup ([Backup](backup.md)): `modules/infra/backup.nix` would dump every database nightly with `pg_dumpall` to `/var/backup/postgresql/all.sql` before the 05:00 restic run. `my.infra.backup.enable` is `false` today, so **no automatic dump runs yet**. Use the manual dump below.

## Hook it up
Apps on this PC connect through the socket. A new app that needs a database gets it the same way FreshRSS does: in its module,
```
services.postgresql = {
  enable = true;
  ensureDatabases = [ "NAME" ];
  ensureUsers = [ { name = "NAME"; ensureDBOwnership = true; } ];
};
```
and the app runs as a system user called `NAME` and connects to host `/run/postgresql`. Its unit should wait for `postgresql-setup.service` (`after` and `requires`), as FreshRSS and the hub do. Remember the restart warning above.

Nothing on the tailnet or the home network can reach Postgres; there is no Tailscale route for it.

## Use it
**Open a database prompt (psql).** Pick the user that owns the data. Each asks for your password (sudo).

1. As the database superuser `postgres` (can see everything):
   ```sh
   sudo -u postgres psql
   ```
   Why: for looking around and for admin work.
   Check: the prompt reads `postgres=#`.
2. As an app's own role, in its own database:
   ```sh
   sudo -u freshrss psql freshrss
   ```
   ```sh
   sudo -u jarvis psql jarvis
   ```
   Why: you see exactly what the app sees, with its rights and no more.
   Check: the prompt shows the database name, for example `freshrss=>`.
3. List every database and its owner (this is how to see Immich's database name):
   ```sh
   sudo -u postgres psql -l
   ```
   Then for Immich, open it as the owner shown in that list, for example `sudo -u OWNER psql DBNAME`.

Handy commands inside psql (type them at the prompt):

| Command | What it does |
|---|---|
| `\l` | list databases |
| `\c NAME` | switch to database NAME |
| `\dt` | list tables in this database |
| `\du` | list roles |
| `\q` | quit |

**Dump one database to a file** (a copy you can restore later):
1. Make the dump. It runs as `postgres`, and the file is written by your own shell into your home folder.
   ```sh
   sudo -u postgres pg_dump freshrss > ~/freshrss-$(date +%F).sql
   ```
   Swap `freshrss` for `jarvis` or Immich's database name.
   Why: a plain SQL copy of that one database, safe to make while the app runs.
   Check:
   ```sh
   ls -lh ~/freshrss-*.sql
   ```
   The file should not be tiny, and `head -n 20 ~/freshrss-*.sql` should show `PostgreSQL database dump`.
2. Dump everything at once (what the nightly backup would do):
   ```sh
   sudo -u postgres pg_dumpall > ~/all-databases-$(date +%F).sql
   ```
   For Immich, also follow Immich's own guide (https://docs.immich.app/administration/backup-and-restore): the photos in `/vault/immich` and the database belong together.

**Restore one database from a dump** (replaces what is there now; cannot be undone, so make a fresh dump first):
1. Stop the app that uses it, for example FreshRSS:
   ```sh
   sudo systemctl stop phpfpm-freshrss.service freshrss-updater.timer
   ```
2. Drop and recreate the empty database with the same owner:
   ```sh
   sudo -u postgres dropdb freshrss
   ```
   ```sh
   sudo -u postgres createdb -O freshrss freshrss
   ```
3. Load the dump (your shell reads the file, psql writes it in):
   ```sh
   sudo -u postgres psql -d freshrss < ~/freshrss-2026-12-06.sql
   ```
4. Start the app again and check it works:
   ```sh
   sudo systemctl start phpfpm-freshrss.service freshrss-updater.timer
   ```

## Start, stop, restart
Each asks for your password. Stopping Postgres stops Immich, FreshRSS and the Cassini hub from working until it is back.
```sh
sudo systemctl restart postgresql.service
```
```sh
sudo systemctl stop postgresql.service
```
```sh
sudo systemctl start postgresql.service
```
Check:
```sh
systemctl is-active postgresql.service
```

## Health and logs
```sh
systemctl status postgresql.service --no-pager
```
```sh
systemctl status postgresql-setup.service --no-pager
```
```sh
journalctl -u postgresql.service -b -n 50 --no-pager
```
```sh
nixctl logs postgresql
```
```sh
pg_isready -h /run/postgresql
```
```sh
psql --version
```
```sh
ls -l /run/postgresql
```
```sh
ls /var/lib/postgresql
```
```sh
ss -ltn 'sport = :5432'
```
- `pg_isready` printing `accepting connections` means the server is up.
- `/run/postgresql` should hold the socket file `.s.PGSQL.5432`.
- `ls /var/lib/postgresql` shows the data folder, named after the major version.
- Disk space: `df -h /var/lib/postgresql` (root disk).

## Turn it on or off for good
The full deploy flow (staging, check, promote, Comin) is in [GitOps and deploys](gitops-and-deploys.md); `nixctl` is in [nixctl](nixctl.md).

There is no switch of its own. Postgres runs while any of Immich, FreshRSS or the Cassini hub is on (`my.services.immich.enable`, `my.services.freshrss.enable`, `my.services.jarvis-hub.enable` in `hosts/nixos/default.nix`). Turning all three off stops it. The backup module also refuses to build without it. Flow, as for any module:
1. ```sh
   cd /etc/nixos && git switch staging && git pull
   ```
2. Edit the lines, then:
   ```sh
   git commit -am "describe the change" && git push
   ```
3. Check: GitHub, Actions, `check` goes green; within about 60 s Comin switches; then `systemctl is-active postgresql.service`.

## Change its settings
- Databases and roles: the `services.postgresql` block in the module that owns them (see the table). Each change restarts Postgres, Immich and the hub for a few seconds on that deploy.
- Server settings (memory, connections): `services.postgresql.settings` in one of those modules (none are set today). Don't change the Postgres major version casually: a new major version starts with an empty data folder and needs a dump and restore.
- Flow: edit on `staging`, commit, push, wait for the check and Comin, then `pg_isready -h /run/postgresql`.

## Troubleshooting
| Symptom | Cause | Check | Fix |
|---|---|---|---|
| Immich, FreshRSS and the hub all fail at once | Postgres down | `systemctl is-active postgresql.service`, `journalctl -u postgresql.service -b -n 50 --no-pager` | `sudo systemctl start postgresql.service`; read the error if it won't start |
| An app says its role or database doesn't exist | `postgresql-setup` failed | `systemctl status postgresql-setup.service --no-pager` | Read its log; `sudo systemctl restart postgresql-setup.service` |
| `psql: FATAL: Peer authentication failed` | You connected as a different Linux user than the role | none | Use `sudo -u ROLE psql DB`, or `sudo -u postgres psql` |
| `psql` says no such file for the socket | Server down, or the wrong host | `ls -l /run/postgresql` | Start Postgres; connect with `-h /run/postgresql` |
| Disk full | Data folder grew | `df -h /var/lib/postgresql` | Free space on the root disk |
| A deploy briefly took Immich down | A database or role list changed | `journalctl -u postgresql.service -b -n 50 --no-pager` | Expected; it comes back in seconds |

## Remove it
1. Turn off every app that uses it (Immich, FreshRSS, Cassini hub). Postgres then stops at the next deploy.
2. What stays: the data folder under `/var/lib/postgresql` with all three databases. Nothing deletes it.
3. To get it back: turn an app back on; Postgres starts with the same data.
4. To drop one app's database for good (cannot be undone): dump it first, then `sudo -u postgres dropdb NAME`.

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
