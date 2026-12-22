# The Jarvis-to-Cassini move (one time)

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/cassini/cassini-move.nix` (temporary) · **Written:** 2026-12-21

On the deploy that renamed Jarvis to Cassini (restructure stage 4), the unit `cassini-move` moved three things once, with no password: the Postgres database `jarvis` → `cassini`, the role `jarvis` → `cassini`, and the voice folder `/var/lib/jarvis-voice-tts` → `/var/lib/cassini-voice`. The Linux users kept their numbers (`cassini` is uid 970 as `jarvis` was, `cassini-voice` is uid 972 as `jarvis-voice` was), so no file needed a new owner. A later restructure pull request removes the unit from the config; the copy it made stays.

## What it does, in order

It runs after `postgresql.service` and before `postgresql-setup`, `cassini-hub`, `cassini-voice`, `cassini-db-readonly` and `cassini-index-tablespace`. The hub and the voice require it, so they don't start if it fails.

1. **Checks, before any change.** Nothing may be connected to `jarvis`. A `cassini` database may exist only if it is empty (an earlier `postgresql-setup` makes one), a `cassini` role only if it holds nothing else, and `/var/lib/cassini-voice` must not exist yet. The voice folder must belong to uid 972. If any check fails it says why in its log and changes nothing.
2. **Copy.** `pg_dump` (custom format) of `jarvis` and `pg_dumpall --roles-only` into `/var/lib/cassini-move`, root-only, with the date in the file names. It writes every table's exact row count next to them.
3. **Prove the copy restores.** It restores the copy into a scratch database, `cassini_move_check`, and compares the table list and row counts with the original. Any difference: it stops, keeps the copy, renames nothing.
4. **Rename.** Database `jarvis` → `cassini`, role `jarvis` → `cassini` (an empty `cassini` from `postgresql-setup` is dropped first), folder `/var/lib/jarvis-voice-tts` → `/var/lib/cassini-voice` (a rename on the same disk; the venv only points at the Nix store, so it needs no reinstall).
5. **Compare again**, `cassini` against the copy's counts, then drop only the scratch database.

Run again, it finds each step done and changes nothing. Its log (`journalctl -u cassini-move`) has the steps and totals only; table names and counts are in `/var/lib/cassini-move`.

## Check it after the deploy
```sh
journalctl -u cassini-move -b --no-pager -o cat
```
Check: the last line is `cassini-move: done`, and it says `restored copy matches` and `cassini matches the copy`.
```sh
systemctl is-active cassini-move cassini-hub cassini-voice
```
```sh
psql -d cassini -c 'select count(*) from messages'
```
(Your read-only role, no password.)

## The way back
Only if something is wrong after the move. Each line asks for your password.

1. Put the names back by hand first, in this order. (If the revert below deployed first, the old config's `postgresql-setup` would make a new, empty `jarvis` and block the rename.)
```sh
pkexec systemctl stop cassini-hub cassini-voice
```
```sh
pkexec runuser -u postgres -- psql -c 'ALTER DATABASE cassini RENAME TO jarvis'
```
```sh
pkexec runuser -u postgres -- psql -c 'ALTER ROLE cassini RENAME TO jarvis'
```
```sh
pkexec mv -T /var/lib/cassini-voice /var/lib/jarvis-voice-tts
```
   Then revert the merge of the stage 4 pull request on `staging` (`git revert -m 1 <merge commit>`), open it as a pull request and merge it right away, so the config uses the old names again and starts `jarvis-hub` and `jarvis-voice`. Don't reboot in between: on a boot the move unit would run again.
2. If the database itself is damaged, restore the copy instead of renaming (the file name has the date):
```sh
pkexec ls /var/lib/cassini-move
```
```sh
pkexec runuser -u postgres -- createdb -O jarvis jarvis
```
```sh
pkexec sh -c 'runuser -u postgres -- pg_restore -h /run/postgresql --exit-on-error -d jarvis < /var/lib/cassini-move/jarvis-DATE.dump'
```
The roles as they were are in `roles-DATE.sql` next to it.

These steps were run in a test machine (see the pull request); they have not been needed on the desktop.

## Remove it
A later restructure pull request turns the unit off and deletes `modules/cassini/cassini-move.nix`. `/var/lib/cassini-move` (the copy) stays until you delete it.
