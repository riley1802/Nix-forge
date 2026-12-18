# Agent access (password-free service control and a read-only database role)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/infra/agent-access.nix` · **Last checked:** 2026-12-18

**Status:** ON once this change deploys. The rule logic and the database grants were tried on a stand-in (a polkit rule run in Node, and a throwaway Postgres 17); polkit itself and the real Postgres have not run it yet.

Agents that work on this desktop as `rileyt` kept stopping at a password prompt for routine work. This module removes the prompt for two narrow things and nothing else. **There is no passwordless sudo, and no passwordless root.** `pkexec` stays the way to get root.

## At a glance
| | |
|---|---|
| Units | `cassini-db-readonly.service` and `.timer` (the database grants) |
| Config | `modules/infra/agent-access.nix`, `hosts/nixos/default.nix` |
| Secrets | none |

## What is allowed without a password
**1. Four actions on a fixed list of units**, for the user `rileyt` only: `start`, `stop`, `restart` and `reset-failed`.

| Unit | What it is |
|---|---|
| `jarvis-hub.service` | the Cassini hub |
| `jarvis-voice.service` | Jarvis's voice (Chatterbox) |
| `nemotron-speech.service` | speech-to-text |
| `minicpm-ocr.service`, `minicpm-ocr-parse.service` | document OCR |
| `cassini-harrier.service`, `cassini-reranker.service` | knowledge embeddings and re-ranker |
| `cassini-assetlinks.service` | the passkey assetlinks file |
| `cassini-index-tablespace.service` | creates the search-index tablespace |
| `cassini-mail-idle.service`, `cassini-mail-sync.service`, `cassini-mail-sync.timer` | mail sync (off until its secrets exist) |
| `cassini-db-readonly.service`, `cassini-db-readonly.timer` | the read-only role's grants |
| `av1-loop.service`, `av1-loop.timer` | the AV1 re-encode loop and its timer |

**2. Read-only database checks** on the `jarvis` database: as `rileyt`, `psql -d jarvis` signs in with no password (peer auth) as a role named `rileyt` that can only `SELECT`.

Everything else still asks: every other unit (Postgres, the display, Tailscale, the deploy agent, and so on), `enable`, `disable`, editing units, `daemon-reload`, power actions, `kill`, and any other pkexec.

## How to use it
Run `systemctl` directly, **without** `pkexec`, for the listed units:
```sh
systemctl restart jarvis-hub.service
```
```sh
systemctl stop av1-loop.timer av1-loop.service
```
```sh
systemctl reset-failed minicpm-ocr-parse.service
```
`pkexec systemctl ...` is a different check (pkexec asks to run a program as root) and still prompts.

For the database:
```sh
psql -d jarvis -c 'select count(*) from messages'
```

## How it's set up
- A polkit rule (`security.polkit.extraConfig`) answers "yes" to systemd's own `manage-units` check when the caller is `rileyt`, the verb is one of the four, and the unit is in the list. Anything else falls through to the normal prompt.
- `cassini-db-readonly.service` runs after `postgresql-setup.service` as the `postgres` user. It makes a login role named after the user (no superuser, no create-database, no create-role, no replication), sets `default_transaction_read_only = on` for it, and grants `USAGE` on schema `public` and `SELECT` on every table of the `jarvis` database. It then takes the grant back on the sign-in tables: `auth_pin`, `auth_user`, `auth_sessions`, `auth_events` and `passkeys`, so the PIN hash and sessions cannot be read. It does not restart Postgres.
- `cassini-db-readonly.timer` repeats that hourly, so tables the hub adds later become readable within the hour. To refresh now: `systemctl restart cassini-db-readonly.service`.
- The role can read what is in the `jarvis` database otherwise, including chat history, the health log and Cassini's files. Other databases (Immich, FreshRSS) have no grants for it.
- The role cannot write: it has no write rights, and its sessions default to read-only. It is not a general `psql` as `postgres`.

## Change it
In `hosts/nixos/default.nix`: `my.infra.agent-access.enable`, and optionally `units` (the list above is the default), `database` and `hiddenTables`. Adding a unit to `units` should be a deliberate PR: each one is something an agent can stop or start without a prompt.

## Check it
```sh
systemctl status cassini-db-readonly.service --no-pager
```
```sh
psql -d jarvis -c '\dt'
```
A listed unit should restart without a prompt; `systemctl restart postgresql.service` should still ask for a password.

## Turn it off
Set `my.infra.agent-access.enable = false` and deploy: the polkit rule goes away. The `rileyt` role stays in Postgres (a `DROP OWNED BY rileyt; DROP ROLE rileyt` as the postgres user removes it).

## Not tested here
Built and evaluated, and the two pieces were tried on stand-ins as described at the top. The real polkit prompt behaviour and the real `psql -d jarvis` have not been tried; do the two checks above after the deploy.
