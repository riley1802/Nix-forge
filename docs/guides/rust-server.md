# Rust game server

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/gaming/rust-server.nix` · **Last checked:** 2026-12-08

A Rust dedicated server with the Carbon mod framework, running as a native systemd service on the desktop. Riley picked every setting on Dec 8, 2026: Carbon, native service, everything 10000x, 3000 map with a random seed, 10 slots, Facepunch's monthly forced wipe only, tailnet only.

## At a glance
| | |
|---|---|
| Join | In Rust press F1, type `client.connect 100.84.132.3:28015` |
| Anti-cheat | Off. Easy Anti-Cheat doesn't run on Linux, so your Steam starts the game without it (Step 2) |
| Ports | 28015/UDP game, 28017/UDP query, 28016/TCP WebRCON. All on `tailscale0` only. Nothing on the LAN or the internet |
| Units | `rust-server.service` (the game), `rust-server-update.service` (runs before each start), `rust-server-rates.path` and `rust-server-rates.service`, `rust-server-wipe-restart.timer` (wipe day, 2 PM) |
| Files | `/var/lib/rust-server/` (game in `server/`, about 10 GB) |
| World save | `/var/lib/rust-server/server/server/rileys-10000x/` |
| Mod files | `/var/lib/rust-server/server/carbon/` (`plugins/`, `configs/`, `modules/`) |
| Secret | `/var/lib/rust-server/rcon-password` (made on first start, never in git) |
| Helper | `pkexec rust-rcon 'command'` sends one console command |
| Homepage | Infra group, "Rust server" card (no web page, so no status dot) |
| Needs | Facepunch recommends 12 GB RAM and 15 GB disk ([wiki](https://wiki.facepunch.com/rust/Creating-a-server)) |

## How it's set up

Source: `modules/gaming/rust-server.nix`. Turned on in `hosts/nixos/default.nix` with `my.gaming.rust-server.enable = true;`.

### The three steps at every start

1. **`rust-server-update`** (oneshot, as user `rust-server`):
   - If it last succeeded under an hour ago, it skips everything below and logs `updated under an hour ago, skipping`. So a crash restart, or the one-time rates restart, doesn't redo a full SteamCMD verify. The mark is the file `/var/lib/rust-server/updated-at`, written only when SteamCMD succeeds.
   - SteamCMD runs `+force_install_dir /var/lib/rust-server/server +login anonymous +app_update 258550 validate +quit`. App 258550 is the Rust dedicated server. No Steam account is needed.
   - Downloads Carbon's newest production build for Linux (`Carbon.Linux.Release.tar.gz` from Carbon's GitHub releases) and unpacks it over the game. Unpacking leaves `carbon/configs`, `carbon/plugins` and `carbon/data` alone.
   - Downloads any of the three plugins that are missing from `carbon/plugins/`: CraftingController, BetterLoot, QuickSmelt (from umod.org). A plugin that is already there is not replaced, so an update upstream does not change your server by surprise.
   - If any download fails (no internet, a site down), it logs it and the game starts on what is already installed.
2. **`rust-server-prepare`** (before the game, inside `rust-server.service`):
   - Patches two uMod plugins that call Rust code Facepunch removed, so Carbon can compile them. CraftingController: drops `task.cancelled = true;` (the instant bulk craft already returns true). Quick Smelt: `cookable.CanBeCookedByAtTemperature(temperature)` becomes `temperature > cookable.lowTemp && temperature < cookable.highTemp`. Each edit only matches the broken code, so a fixed version from uMod is left alone.
   - Picks the map seed (see [Wipes and the map seed](#wipes-and-the-map-seed)).
   - Makes the RCON password once and writes it into `server/rileys-10000x/cfg/server.cfg`, which Rust reads at start.
   - Puts the 10000x values into the config files from the last run.
3. **The game**: `steam-run bash carbon.sh` with the settings below. `bash` runs it because Carbon's tarball ships `carbon.sh` without the execute bit, and every update unpacks it again. `carbon.sh` is Carbon's own launcher: it sets `LD_PRELOAD` to Unity Doorstop (`libdoorstop.so`) so Carbon loads into the game, then starts `RustDedicated`. `steam-run` gives the game the normal Linux library paths it expects, which NixOS does not have.

### Server settings

| Setting | Value |
|---|---|
| `server.hostname` | `Riley's 10000x` |
| `server.description` | `Tailnet only. Everything 10000x.` |
| `server.identity` | `rileys-10000x` (the save folder name) |
| `server.level` | `Procedural Map` |
| `server.worldsize` | `3000` |
| `server.seed` | random, new at each forced wipe |
| `server.maxplayers` | `10` |
| `server.port` / `server.queryport` / `rcon.port` | `28015` / `28017` / `28016` |
| `rcon.web` | `1` (WebRCON) |

Stopping sends SIGINT, which makes Rust save the world before it quits. systemd waits up to 3 minutes for that.

### The rates

Riley's pick: "everything 10000x, absolutely everything", smelting included.

| What | Where it's set | Value |
|---|---|---|
| Gathering (trees, nodes, animals) | Carbon module Gather Manager, `Gather`, every entry | 10000 |
| Picking up (hemp, stones on the ground) | Gather Manager, `Pickup`, every entry | 10000 |
| Quarries | Gather Manager, `Quarry`, every entry | 10000 |
| Excavator | Gather Manager, `Excavator`, every entry | 10000 |
| Stack sizes | Carbon module Stack Manager, `GlobalMultiplier` | 10000 (wood 1,000 becomes 10,000,000) |
| Crafting | CraftingController, `Default crafting rate multiplier…` | 0 = instant. Faster than instant doesn't exist |
| Loot amounts | BetterLoot, `Loot Multiplier` | 10000 |
| Scrap in loot | BetterLoot, `Scrap Multipler` (their spelling) | 10000 |
| Blueprints in loot | BetterLoot, `Blueprint Weight` | 1.0, its maximum. It's a weight between 0 and 1, so 10000x isn't possible |
| Smelting speed | Quick Smelt, `Speed Multipliers` `global` | 10000 |
| Smelting output | Quick Smelt, `Output Multipliers` `global` `global` | 10000 |
| Quick Smelt for everyone | Quick Smelt, `Use Permission` | false (no permission needed) |

Fuel stays vanilla per item smelted. Quick Smelt's speed setting makes the furnace tick faster, and fuel drains once per tick, so fuel goes 10000x faster per second but buys the same amount of smelting. The two fuel settings are left at 1.

Gather and stack changes force the server's Modded tag. That doesn't matter here, because a tailnet-only server is not on the public list.

**How the values get there.** Carbon and each plugin write their own config file, with 1x values, the first time they load. `rust-server-rates` then edits only keys that already exist in those files, so a renamed key upstream is skipped instead of adding junk. On the very first start, `rust-server-rates.path` notices the new files, waits for the game's `Server startup complete` line from the current run (up to 40 minutes; every plugin that loads has written its file by then), puts in 10000x and restarts the server once. A plugin that fails to load doesn't hold it up; its rate just stays vanilla. After that, every start applies them again before the game loads. It never restarts the server more than once per 30 minutes.

## Use

### Step 1: First start

**Do:** nothing. Comin deploys the merge and the server starts on its own.

**What and why:** the first start downloads about 10 GB, generates a 3000 map, then restarts once to load the 10000x rates. Expect 20 to 40 minutes before you can join.

**Check:**

```sh
systemctl status rust-server-update rust-server --no-pager
```

```sh
journalctl -u rust-server-update -u rust-server -u rust-server-rates -f
```

Done when the log shows `rust-server-rates: restarting the server to load the new rates`, then after the restart a line with `Server startup complete`.

### Step 2: Join

**Do, once per computer you play on:** in Steam, right-click Rust, choose **Properties**, and paste this into **Launch Options**:

```text
bash -c 'exec "${@/Rust.exe/RustClient.exe}"' -- %command%
```

**What and why:** Rust's normal launcher (`Rust.exe`) starts Easy Anti-Cheat first, and Facepunch doesn't allow EAC on Linux, so the game never opens. This option swaps in `RustClient.exe`, the game itself, so EAC never loads. A client without EAC can only join a server that has EAC off, so the server starts with `+server.secure 0 +server.encryption 0 +server.eac 0`. Official and most community servers will still reject you on Linux. Source: [Deadlock Rust's Linux page](https://rust.deadlock.com/) for the launch option, [HostHavoc](https://hosthavoc.com/wiki/game-servers/rust/disable-eac) for the server settings.

**Check:** Rust opens to the main menu instead of failing at the anti-cheat step.

**Do:** press F1, type:

```text
client.connect 100.84.132.3:28015
```

**What and why:** the server is tailnet only, so it's not in the server browser. Tailscale must be on for the PC or laptop you play from.

**Check:** you spawn on the beach. Hit a tree once with a rock: you get tens of thousands of wood instead of a handful.

### Step 3: Make yourself admin

**Do:** find your SteamID64 (a 17-digit number starting with 7656, shown on your Steam profile page under Account details), then:

```sh
pkexec rust-rcon 'ownerid 7656XXXXXXXXXXXXX "Riley" "owner"'
```

```sh
pkexec rust-rcon 'server.writecfg'
```

Then disconnect and join again.

**What and why:** `ownerid` makes you owner (full admin). `server.writecfg` saves it into `users.cfg` so it survives restarts.

**Check:** in game press F1 and type `ownerid`; or run:

```sh
pkexec rust-rcon 'moderatorid' ; pkexec rust-rcon 'ownerid'
```

### Step 4: Let a friend in

**Do:** in the Tailscale admin console, open the desktop (`nixos`) and choose **Share**. Send the link to your friend. They need their own Tailscale account and the Tailscale app.

**What and why:** sharing gives them this one machine, not your whole tailnet, and doesn't add them as a user. To limit them to the game port, add a grant to the tailnet policy for `autogroup:shared` with only `udp:28015` and `udp:28017`.

**Check:** they run `client.connect 100.84.132.3:28015` and join. A friend on Windows can join with the normal launcher; a friend on Linux needs the launch option from Step 2.

## Day to day

| Task | Command |
|---|---|
| Who's on | `pkexec rust-rcon 'status'` |
| Say something in chat | `pkexec rust-rcon 'say Server restarts in 5 minutes'` |
| Save now | `pkexec rust-rcon 'server.save'` |
| Restart | `pkexec systemctl restart rust-server` (installs updates too, unless it updated under an hour ago) |
| Restart and force an update | `pkexec systemctl start rust-server-wipe-restart` (same as wipe day; does nothing if the server is stopped) |
| Stop | `pkexec systemctl stop rust-server` |
| Keep it off at boot | set `my.gaming.rust-server.enable = false;` (files stay) |
| List plugins | `pkexec rust-rcon 'c.plugins'` |
| List Carbon modules | `pkexec rust-rcon 'c.modules'` |
| Live log | `journalctl -u rust-server -f` |

`rust-rcon` reads the password itself, so it needs `pkexec`. It talks to `127.0.0.1:28016` and prints only the reply to your command.

Any WebRCON tool also works from a tailnet device: address `100.84.132.3`, port `28016`, and the password from:

```sh
pkexec cat /var/lib/rust-server/rcon-password
```

## Wipes and the map seed

Riley's pick: Facepunch's monthly forced wipe only. There is no extra wipe timer.

- Facepunch's forced wipe is the first Thursday of each month, around 1 PM Central. The update changes the save format, so the old map and blueprints stop loading.
- The server only picks up an update when it restarts. So `rust-server-wipe-restart.timer` restarts it on wipe day, the first Thursday of the month at 2 PM Central (Riley's pick, Dec 8 2026). The restart clears the one-hour mark and runs `rust-server-update` first, which installs the new Rust build and Carbon's matching one. If the server is stopped at that time, it stays stopped.
- Next wipe-day restarts: Jan 7, Feb 4, Mar 4 and Apr 1, 2027, all at 2 PM.
- If Facepunch ships late (after 2 PM) and friends get a version error, run the wipe-day restart again by hand:

```sh
pkexec systemctl start rust-server-wipe-restart
```

- Check the timer:

```sh
systemctl list-timers rust-server-wipe-restart --no-pager
```

- **Seed:** `rust-server-prepare` keeps the seed in `/var/lib/rust-server/seed`. It makes a new random one only when a new wipe month has started (first Thursday, from noon Central) **and** the Rust build changed since the seed was made. So a restart on wipe morning before Facepunch's update keeps the old map, and a mid-month patch keeps the map too. The save file name contains the seed, which is why the seed only changes at a forced wipe.
- See the current seed: `cat /var/lib/rust-server/seed`.

## Changing things

- **A rate:** change the value in `modules/gaming/rust-server.nix` (the `rate` line covers all of them; the jq filters in `rust-server-rates` show each key), merge, then restart. Editing the JSON on disk by hand works until the next start, which puts the module's value back.
- **A setting from the table above:** change the `start` script in the module.
- **Update one plugin:** delete it, then restart with a forced update:

```sh
pkexec rm /var/lib/rust-server/server/carbon/plugins/QuickSmelt.cs
```

```sh
pkexec systemctl start rust-server-wipe-restart
```

- **Add a plugin:** add its uMod name to the `plugins` list in the module. Carbon runs most Oxide/uMod plugins.
- **Wipe early (not part of Riley's plan):** stop the server, delete `seed`, start it. This is a full map wipe.

## Troubleshooting

| Symptom | Check | Fix |
|---|---|---|
| Can't connect | `systemctl status rust-server`; is Tailscale on for your PC? | Wait for `Server startup complete`; `tailscale status` on both ends |
| "Wrong version" after a Thursday | Facepunch updated after the 2 PM restart, or mid-month | `pkexec systemctl start rust-server-wipe-restart` |
| Rates are 1x | `journalctl -u rust-server-rates -n 50` | Restart once; if a line says `could not read`, the file was mid-write |
| Rust won't open, or stops at Easy Anti-Cheat | Steam, Rust, **Properties**, **Launch Options** | Paste the launch option from Step 2 |
| Kicked on join with an anti-cheat or authentication message | `journalctl -u rust-server \| grep -i -E 'secure\|encryption\|eac'` | The server must start with `server.secure 0` and `server.encryption 0`; check the start line in `systemctl cat rust-server` |
| A plugin says `Failed compiling` | `journalctl -u rust-server \| grep -A3 'Failed compiling'` | Facepunch removed something it uses. Look for a newer version on uMod, or add a patch like the two in `rust-server-prepare` |
| A plugin is missing | `ls /var/lib/rust-server/server/carbon/plugins` | The download failed; `pkexec systemctl start rust-server-wipe-restart` tries again |
| Carbon didn't load | `journalctl -u rust-server | grep -i carbon` | Carbon may lag a Rust update by hours; restart later |
| Out of memory | `free -h` | Facepunch recommends 12 GB; a 3000 map uses less, but not much |
| Update unit fails | `journalctl -u rust-server-update -n 80` | SteamCMD retries next start; the game still starts on the old build |
| `rust-server` shows `failed` and `start-limit-hit` | `journalctl -u rust-server -n 80` | The game failed to start 5 times in 15 minutes, so systemd stopped trying. Fix the cause in the log, then `pkexec systemctl reset-failed rust-server` and `pkexec systemctl start rust-server` |

## Remove

1. Set `my.gaming.rust-server.enable = false;` in `hosts/nixos/default.nix` and merge. Units, firewall rules and the Homepage card need removing from `modules/services/homepage.nix` too.
2. The files stay in `/var/lib/rust-server`. Deleting them deletes the world and the RCON password; ask first.

## Tested

Checked in the cloud before the PR, not on the desktop:
- The module evaluates on NixOS 26.05 and the firewall ends up as UDP 28015 and 28017 plus TCP 28016 on `tailscale0` only.
- `rust-server-rates`, `rust-server-prepare` and `rust-rcon` build (shellcheck passes). The rates script, run twice on sample config files shaped like the plugins' real keys, set every value above on the first run and changed nothing on the second. The seed script kept the seed on a restart and on a mid-month patch, and made a new one only for a new wipe month with a new build.
- Carbon's Linux tarball (Dec 3, 2026 build) was downloaded and read: `carbon.sh` sources `carbon/tools/environment.sh`, which sets Doorstop's `LD_PRELOAD` and starts `RustDedicated`.

On the desktop, Dec 8 2026 (Riley's log after the first deploy):
- SteamCMD under the service works: `Success! App '258550' fully installed.`
- The first version failed every start with `carbon.sh: Permission denied` (exit 126) and looped about 976 times, redoing the SteamCMD verify each time. Carbon's tarball ships `carbon.sh` as mode 644 (checked in the Dec 3 2026 build), so the game now starts it with `bash`. In the cloud, the update script's one-hour skip was tested with a stand-in SteamCMD: a fresh run updates and writes the mark, a second run within the hour skips, a mark older than an hour updates again, and a failed SteamCMD writes no mark.
- After that fix the game started (Carbon, BetterLoot, `Server startup complete`). Carbon wrote `carbon/modules/GatherManager/config.json` and `carbon/modules/StackManager/config.json` with the key names the rates script edits, both `"Enabled": false` at 1.0. CraftingController and QuickSmelt wrote no config file on that start.
- CraftingController 3.3.7 and Quick Smelt failed to compile under Carbon: `'ItemCraftTask' does not contain a definition for 'cancelled'` and `'ItemModCookable' does not contain a definition for 'CanBeCookedByAtTemperature'`. The prepare step now patches both (tested in the cloud on those exact lines, twice, with the second run changing nothing). Whether `lowTemp` and `highTemp` still exist in Rust's code was not checked; if they don't, Quick Smelt fails to compile again and only smelting stays vanilla.
- The RCON password step used `tr < /dev/urandom | head`, which can fail under `pipefail`. It now uses `head -c 64 /dev/urandom | base64` and keeps the first 32 letters and digits (tested 8 times). The desktop's existing password is kept.
- The first version of `rust-server-rates` waited for all 5 files, so the two missing plugin files stalled it for its full 40 minutes. It now waits for `Server startup complete` instead.

Not yet run on the desktop:
- Easy Anti-Cheat off: `server.secure 0`, `server.encryption 0`, `server.eac 0` added to the start line (Dec 8). Not yet seen on the desktop: whether a client started with the launch option can join, and whether `server.eac` is still a real convar (hosting guides set it; a uMod post says it was removed).
- Joining the server, and the 10000x values in game.
- Quick Smelt at 10000x speed (no cap in its code, but untested this high), and why CraftingController and QuickSmelt wrote no config.
- `rust-rcon` against a running server.
- The wipe-day timer was checked with `systemd-analyze calendar` (next: Thu Jan 7 2027, 2 PM CST), not run.
- Stack sizes at 10000x: a stack is a 32-bit number in Rust, so any item whose normal stack is over 214,748 would overflow. No common item is that high, but this was not checked item by item.
