# Cassini's /data layout

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/services/cassini-data.nix` · **Last checked:** 2026-12-17

**Status:** ON once this change deploys. Built and evaluated, but not run on the desktop yet.

`/data` (the Samsung 256 GB NVMe) is Cassini's home for everything that is not a default Linux or Postgres location. The old Obsidian notes that were there were deleted on Dec 17, 2026 (Riley's yes), so the disk starts empty.

## At a glance
| | |
|---|---|
| Address | none (folders and a database setting, no service) |
| Units | `cassini-index-tablespace.service` (one-shot, stays "active" after it runs) |
| Config | `modules/services/cassini-data.nix`, `modules/infra/backup.nix`, `hosts/nixos/default.nix` |
| Data | `/data/knowledge`, `/data/postgres-index`, `/data/cache`, and `/data/mail` (made by [Cassini mail sync](cassini-mail.md)) |
| Secrets | none |

## What lives where
| Path | What | Owner and mode | In the backup |
|---|---|---|---|
| `/data/knowledge` | the knowledge-base folder: documents Cassini reads | `rileyt:cassini-data`, `2770` (group can write, new files keep the group) | yes |
| `/data/postgres-index` | the Postgres tablespace `cassini_index`: the search-index (Harrier embedding) tables | `postgres:postgres`, `0700` | no |
| `/data/cache` | caches that can be rebuilt | `rileyt:cassini-data`, `2770` | no |
| `/data/mail` | the Maildir from mail sync | `cassini-mail:cassini-mail`, `0750` | no |

- **Core records stay on `/`.** The hub's chat, history, schedule and health data live in the shared Postgres in its default tablespace on the root disk. Only a table created `TABLESPACE cassini_index` lands on `/data`.
- Group `cassini-data` has these members: `rileyt`, plus `jarvis` and `cassini-knowledge` while those modules are on. Add a member in `modules/services/cassini-data.nix` if another service needs the folders.
- `/data` itself stays `rileyt:users`, mode `755` (as it was), so Postgres and the services can walk down into it.

## The search-index tablespace
- `cassini-index-tablespace.service` runs once per boot as the `postgres` user, after `postgresql-setup.service`. If the tablespace `cassini_index` does not exist it runs `CREATE TABLESPACE cassini_index LOCATION '/data/postgres-index'`. It also grants `CREATE` on it to the roles in `indexRoles` (default: `jarvis`) when those roles exist. It does not restart Postgres.
- **Nothing creates the index tables yet.** When the hub builds the search index, its tables and indexes must be created with `TABLESPACE cassini_index`, for example `CREATE TABLE chunk_embeddings (...) TABLESPACE cassini_index;`.
- Postgres itself does not wait for `/data`. If `/data` is not mounted, Postgres still starts and the core data works; only queries on the index tables fail until `/data` is back.
- Do not move or delete `/data/postgres-index` by hand while Postgres is using it.
- `postgresql.service` is sandboxed (`ProtectSystem=strict`), so the module adds `/data/postgres-index` to its `ReadWritePaths` (with a leading `-`, so Postgres still starts when `/data` is missing). Without that, `CREATE TABLESPACE` fails with "could not set permissions on directory ... Read-only file system" (seen on the first deploy). Adding it restarts Postgres once on the deploy that carries it.

## Backup
The backup (still off: `my.infra.backup.enable = false`) now includes `/data`, and `my.infra.backup.exclude` leaves out `/data/mail` (the provider still has the mail), `/data/postgres-index` and `/data/cache`. The knowledge folder is copied.

**Known gap:** the nightly `pg_dumpall` dumps every table, so the rows of the index tables still end up in `/var/backup/postgresql/all.sql`, even though the tablespace folder is skipped. Leaving them out of the dump would need the index tables in their own database (dumped with `--exclude-database`). Not done here; decide before the backup is switched on, once the index is large.

## Check it
```sh
ls -ld /data/knowledge /data/postgres-index /data/cache
```
```sh
systemctl status cassini-index-tablespace.service --no-pager
```
```sh
pkexec --user postgres psql -c '\db+'
```
(the last one asks for your password and lists tablespaces with their folders.)

## Turn it on or off for good
`my.services.cassini-data.enable` in `hosts/nixos/default.nix`. Turning it off leaves the folders and the tablespace in place; remove them by hand (drop the tables, then `DROP TABLESPACE cassini_index`) only after nothing uses them. The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md).

## Change its settings
`indexRoles` (who may create index tables), the group members list and the folder modes, in `modules/services/cassini-data.nix`; `exclude` in `modules/infra/backup.nix` or `hosts/nixos/default.nix`.

## Not tested here
Checked by building the desktop's system and the formatters and linters. The folders, the tablespace service and a real `CREATE TABLESPACE` have not run on the desktop.
