# The Jarvis-to-Cassini move (done, Dec 2026)

**Device:** NixOS desktop (`nixos`) · **Written:** 2026-12-21 · **Updated:** 2026-12-22

On the deploy that renamed Jarvis to Cassini (restructure stage 4), a one-time unit, `cassini-move`, moved three things, with no password:

| Was | Now |
|---|---|
| Postgres database and role `jarvis` | `cassini` |
| `/var/lib/jarvis-voice-tts` | `/var/lib/cassini-voice` |

The Linux users kept their numbers (`cassini` is uid 970 as `jarvis` was, `cassini-voice` is uid 972 as `jarvis-voice` was), so no file needed a new owner. The move worked on the first try. The unit is gone from the config; its code is in git history (`modules/cassini/cassini-move.nix`).

## The copy it made

Before renaming anything it saved a full copy in `/var/lib/cassini-move` (root only). It stays until you delete it.

| File | Holds |
|---|---|
| `jarvis-DATE.dump` | the whole database (`pg_dump` custom format) |
| `roles-DATE.sql` | the Postgres roles as they were |
| `counts-DATE.*` | every table's row count before and after |

## Get something back from the copy

The copy is from the moment of the move: nothing written since is in it. So restore it next to the live database, never over it. Each line asks for your password.

```sh
pkexec ls /var/lib/cassini-move
```
```sh
pkexec runuser -u postgres -- createdb -O cassini cassini_from_copy
```
Put the date from the first command in place of `DATE`:
```sh
pkexec sh -c 'runuser -u postgres -- pg_restore -h /run/postgresql --no-owner --role=cassini --exit-on-error -d cassini_from_copy < /var/lib/cassini-move/jarvis-DATE.dump'
```
Look at what you need:
```sh
pkexec runuser -u postgres -- psql -d cassini_from_copy
```
Remove the side database when you're done:
```sh
pkexec runuser -u postgres -- dropdb cassini_from_copy
```

## The old names are gone for good

The hub reads only `CASSINI_` settings now (Cassini PR #61), so going back to the `jarvis` names is no longer a matter of renaming things back.
