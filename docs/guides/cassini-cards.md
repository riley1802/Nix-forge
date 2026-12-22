# Cassini cards

**Device:** NixOS desktop (`nixos`) · **Hub module:** `modules/cassini/cassini-hub/cassini-hub.nix` · **Feeds:** [FreshRSS](freshrss.md)

Cassini writes one card an hour from 10 AM to midnight, America/Chicago (15 cards a day). Each card comes from unread FreshRSS items in the last 48 hours. Qwen3.6 writes the card text. Nothing is invented: if a category is missing, empty, FreshRSS is down, Minty is busy, or a game is running on Minty, that slot is skipped and logged.

The hub pin is **not** moved in this change. Cards start only after the Cassini hub and app PRs are merged and a later Nix-forge PR bumps the pin.

## Schedule
| Hour (Central) | Slot | FreshRSS category |
|---|---|---|
| 10 AM | local news | Local news |
| 11 AM | gaming | Gaming |
| 12 PM | global news | World news |
| 1 PM | U.S. news | U.S. news |
| 2 PM | self-hosting | Self-hosting |
| 3 PM | homelab | Homelab |
| 4 PM | national news | National news |
| 5 PM | gaming | Gaming |
| 6 PM | homelab | Homelab |
| 7 PM | Cassini picks | every category |
| 8 PM | self-hosting | Self-hosting |
| 9 PM | homelab | Homelab |
| 10 PM | Cassini picks | every category |
| 11 PM | Cassini picks | every category |
| 12 AM | self-hosting | Self-hosting |

Midnight belongs to the day that started at 10 AM. The hub never back-fills a missed hour after a restart. If Minty is off or busy, the slot is retried once 15 minutes later, then skipped for the day.

Category names match `hub/cards.py` in Cassini exactly: `Local news`, `Gaming`, `World news`, `U.S. news`, `Self-hosting`, `Homelab`, `National news`. Cassini picks reads every category.

## Feeds for card topics
These are the starter feeds in `modules/apps/freshrss.nix`. Riley can cut any of them.

| Category | Feeds |
|---|---|
| Homelab | Lawrence Systems, Craft Computing, Raid Owl, Wolfgang's Channel, Jim's Garage, Hardware Haven, Techno Tim, TrueNAS |
| Self-hosting | selfh.st, ServeTheHome, Jeff Geerling, Home Assistant, Docker blog, Noted, XDA Developers, How-To Geek |
| Gaming | MX Bikes news (Steam), BeamNG.drive news (Steam), Rust (Facepunch), PC Gamer, Rock Paper Shotgun, Eurogamer, IGN |
| Local news | KFDA NewsChannel 10, ABC 7 Amarillo, MyHighPlains |
| U.S. news | NPR News, BBC US & Canada, PBS NewsHour, The Guardian US, CBS News US, ABC News US, NBC News US |
| National news | The Hill, NPR Politics, PBS NewsHour Politics, Roll Call, SCOTUSblog, Federal News Network |
| World news | BBC World, NPR World, The Guardian World, Al Jazeera, France 24, DW, UN News, ABC News World |

Local news stayed at three feeds: other Canyon / Amarillo / Panhandle sources did not return a usable free feed from here (Globe-News HTTP 402, Canyon News TLS failure, HPPR empty, Amarillo Tribune 403).

## Turn it on
1. In FreshRSS, open Profile and set the API password.
2. From `/etc/nixos`, run this first so it waits for input, then copy the API password and paste it:

```sh
AGENIX_RULES=secrets/secrets.nix agenix -e freshrss-api-password.age
```

3. Commit `secrets/freshrss-api-password.age` (encrypted only) and deploy. The hub then gets `CASSINI_FRESHRSS_URL`, `CASSINI_FRESHRSS_USER`, and `CASSINI_FRESHRSS_PASSWORD_FILE`.

## Add a feed
- **In chat:** ask Cassini to add a feed, with the URL and category. It checks the URL is a real RSS or Atom feed first. Add, rename, move, and remove all show Undo.
- **In FreshRSS:** open https://nixos.taile9f484.ts.net:8095, add the feed, and put it in the category for that slot.

## Logs
```sh
journalctl -u cassini-hub -n 80 --no-pager
```

## Troubleshooting
| What you see | Likely cause | Check | What to do |
|---|---|---|---|
| App says FreshRSS isn't set up | API password secret missing | `journalctl -u cassini-hub` | Set the FreshRSS API password and create `freshrss-api-password.age` |
| No card at a slot hour | Category missing or no unread items in 48 h | same log, `Cards slot` | Add feeds to that category, or wait for new items |
| `skipped: game running on Minty` | MX Bikes or another Steam game is open | Minty status | Cards wait; a deep page says Cassini will write it when you're done gaming |
| Minty busy / unreachable | PolyStrata off, or another model loaded | `systemctl status cassini-hub`; Minty | The hub retries once after 15 minutes, then skips the day |
| Deep page says the article could not be fetched | Crawl4AI or the site blocked the page | hub log | The page uses feed text and says so; it does not invent details |
