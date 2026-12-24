# Cassini, removed

**Device:** NixOS desktop (`nixos`) · **Removed:** 2026-12-22, on your ask · **Last checked:** 2026-12-22

Cassini was your assistant: an Android app and its services on this desktop. Nothing of it runs here any more, and its saved data was deleted. This page says what was kept and how to get the code back.

## What was taken off

| Part | Was |
|---|---|
| The hub | `cassini-hub`, `https://nixos.taile9f484.ts.net:8443` |
| The public passkey file | `cassini-assetlinks`, published by Tailscale Funnel on 443. Funnel is now off |
| The voice | `cassini-voice` (Chatterbox Turbo, 8092) |
| Message router | `message-router` and its nightly training (8091) |
| Document reader | `minicpm-ocr`, `minicpm-ocr-parse` (8112, 8113) |
| Search models | `cassini-harrier`, `cassini-reranker` (8086, 8110) |
| Release signing | the `nixos-cassini` runner and the signing key's check |
| Agent access | the rule that let agents restart Cassini's services with no password. It listed nothing else |

Its Homepage cards, phone alerts, firewall ports, guides and agent skills went with it.

SearXNG, Crawl4AI and FreshRSS stay: Cassini used them, but they are their own services.

## The messages you sent it

Before anything was deleted, every message **you** sent Cassini was copied into one file, as test questions for a later assistant:

`~/cassini-my-messages.jsonl` on the desktop, readable only by you.

One message per line, oldest first, in JSON: `id`, `chat`, `channel` (`everything` or `health`), `at` (when you sent it) and `text`. None of Cassini's replies are in it. It is the only copy, and it is private: keep it out of every repo.

How many there are:
```sh
wc -l ~/cassini-my-messages.jsonl
```
The first five, as plain text:
```sh
head -5 ~/cassini-my-messages.jsonl | nix shell nixpkgs#jq -c jq -r '.at + "  " + .text'
```

## What was deleted

A one-time unit, `cassini-wipe`, did this on Dec 22 2026 at 11:34 PM. **It can't be undone.** The unit has since been removed; its code is in Nix-forge pull request #166.

| What | Held |
|---|---|
| Postgres database and role `cassini` | chats, tasks, schedule, health logs, cards, sign-in, and Cassini's memory files |
| Postgres tablespace `cassini_index` and `/data/postgres-index` | the place for its search index |
| `/data/knowledge`, `/data/cache` | nothing: folders made for it |
| `/var/lib/cassini-voice`, `/var/lib/cassini-knowledge`, `/var/lib/message-router`, `/var/lib/minicpm-ocr` | downloaded models, Python packages, logs, router corrections |
| `/var/lib/cassini-move` | the copy of the database from the Dec 22 rename |
| `/var/lib/github-runner/cassini`, `/var/log/github-runner/cassini` | the release runner's own files |

It first copied your messages, read the file back, and compared every one with the database: all matched. Then it erased the rest. Immich's and FreshRSS's databases were still there afterwards, and both answered.

See what it did, with sizes, for as long as the system log keeps it:
```sh
journalctl -u cassini-wipe --no-pager -o cat
```

## Still here

| Where | What |
|---|---|
| `/var/lib/github-runner-auth/cassini-token` | the runner's GitHub token, root only. It works until you revoke it (below) |
| Postgres role `rileyt` | the read-only sign-in agents used on the `cassini` database. It can read nothing now |
| `/var/lib/cassini-wipe` | one empty file, the wipe's "done" mark. Nothing reads it |

## Where the secrets stand

Four files stay in `secrets/`, encrypted. No service reads them, except that T3 Code reads the PolyStrata key (second row):

| File | What |
|---|---|
| `cassini-keystore.age`, `cassini-keystore-password.age` | the app's signing key and its password. Without them the installed app can never be updated |
| `cassini-hub-polystrata.age` | the hub's PolyStrata key. Still accepted by PolyStrata (checked Dec 23, 2026), and since then read by [T3 Code](t3code.md) through agenix. Rename it to `polystrata-key.age` when you next edit `secrets/` |
| `freshrss-api-password.age` | the FreshRSS API password it used |

They open with your desktop key, the desktop's own key, or Minty's spare key (`secrets/secrets.nix`).

The GitHub token above still works until you revoke it: on github.com, your profile picture, **Settings**, **Developer settings**, **Personal access tokens**, **Fine-grained tokens**, then **Delete** on Cassini's. The runner's entry is under the Cassini repo's **Settings**, **Actions**, **Runners** (`nixos-cassini`, Offline).

## Get Cassini back

- **The app and the hub's code:** the repo `riley1802/cassini`, commit `da94cd3`. The signed apps are under that repo's Releases.
- **The desktop's part:** the last Nix-forge commit with all of it is `319dca9`. Revert the pull request that removed it, or look at one file with `git show 319dca9:modules/cassini/cassini-hub/cassini-hub.nix`. It starts empty and downloads its models again.

## Tested

In a test machine first: the switch from the old config, the copy, every refusal, the wipe, a second run, and the switch that removed the unit, with a real Cassini hub database, Immich and FreshRSS in one Postgres. Then on the desktop, right after the real wipe: the log, the message file, the folders, the list of databases, and Immich and FreshRSS answering. The pull requests (#165, #166) have the test results.
