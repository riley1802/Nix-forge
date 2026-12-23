# Cassini, removed

**Device:** NixOS desktop (`nixos`) · **Removed:** 2026-12-22, on your ask · **Last checked:** 2026-12-22

Cassini was your assistant: an Android app and its services on this desktop. Nothing of it runs here any more. This page says what it left behind, where that is, and how to get any of it back.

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

## What it left on this desktop

Nothing uses these. **There is no backup of any of them.**

| Where | What |
|---|---|
| Postgres database and role `cassini` | chats, tasks, schedule, health logs, cards, sign-in, and Cassini's memory files |
| Postgres tablespace `cassini_index`, in `/data/postgres-index` | the place for its search index. Part of the live Postgres server: never move or delete the folder by hand |
| `/data/knowledge`, `/data/cache` | folders made for it |
| `/var/lib/cassini-voice`, `/var/lib/cassini-knowledge`, `/var/lib/message-router`, `/var/lib/minicpm-ocr` | downloaded models, Python packages, logs |
| `/var/lib/cassini-move` | a copy of the database from the Dec 22 rename, root only |
| `/var/lib/github-runner/cassini`, `/var/log/github-runner/cassini` | the release runner's own files |
| `/var/lib/github-runner-auth/cassini-token` | the runner's GitHub token, root only |
| Postgres role `rileyt` | the read-only sign-in agents used on the `cassini` database |

`my.system.cassini-leftovers` (`modules/system/cassini-leftovers.nix`) is the one piece of config left. It lets Postgres write to `/data/postgres-index`, so the server Immich and FreshRSS share stays healthy while the tablespace exists.

## Where the secrets stand

Four files stay in `secrets/`, encrypted, and no service reads them:

| File | What |
|---|---|
| `cassini-keystore.age`, `cassini-keystore-password.age` | the app's signing key and its password. Without them the installed app can never be updated |
| `cassini-hub-polystrata.age` | the hub's PolyStrata key |
| `freshrss-api-password.age` | the FreshRSS API password it used |

They open with your desktop key, the desktop's own key, or Minty's spare key (`secrets/secrets.nix`).

The GitHub token above still works until you revoke it: on github.com, your profile picture, **Settings**, **Developer settings**, **Personal access tokens**, **Fine-grained tokens**, then **Delete** on Cassini's. The runner's entry is under the Cassini repo's **Settings**, **Actions**, **Runners** (`nixos-cassini`, Offline).

## Look at what is there

See the database's size, and the tablespace (asks for your password):
```sh
pkexec runuser -u postgres -- psql -c '\l+ cassini' -c '\db+'
```
See the folders' sizes:
```sh
pkexec du -sh /var/lib/cassini-voice /var/lib/cassini-knowledge /var/lib/message-router /var/lib/minicpm-ocr /var/lib/cassini-move /data/knowledge /data/cache /data/postgres-index
```

## Get Cassini back

- **The app and the hub's code:** the repo `riley1802/cassini`, commit `da94cd3`. The signed apps are under that repo's Releases.
- **The desktop's part:** the last Nix-forge commit with all of it is `319dca9`. Revert the pull request that removed it, or look at one file with `git show 319dca9:modules/cassini/cassini-hub/cassini-hub.nix`. Services start on whatever is still on disk and download the rest again.

## Tested

In a test machine, not on the desktop: the switch from the old config to this one, with a real Cassini hub database, Immich and FreshRSS in one Postgres. See the pull request for the results.
