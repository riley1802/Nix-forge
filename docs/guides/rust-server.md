# Rust game server

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/gaming/rust-server.nix` · **On Minty:** `minty/rust-server-watch/` · **Last checked:** 2026-12-28

A Rust dedicated server with the Carbon mod framework, running as a native systemd service on the desktop. Riley picked every setting on Dec 8, 2026: Carbon, native service, everything 10000x, 3000 map with a random seed, 10 slots, Facepunch's monthly forced wipe only, tailnet only.

## At a glance
| | |
|---|---|
| When it runs | Only while Rust is open on Minty. It stops 2 minutes after you close it (see [When it runs](#when-it-runs)) |
| Join | In Rust press F1, type `client.connect 100.84.132.3:28015` |
| Anti-cheat | Off. Easy Anti-Cheat doesn't run on Linux, so your Steam starts the game without it (Step 2) |
| Ports | 28015/UDP game, 28017/UDP query, 28016/TCP WebRCON. All on `tailscale0` only. Nothing on the LAN or the internet |
| Units | `rust-server.service` (the game), `rust-server-update.service` (runs before each start), `rust-server-apply.service` (runs after each start), `rust-server-rates.path` and `rust-server-rates.service`, `rust-server-minty.path` and `rust-server-minty.service` (the 2-minute clock), `rust-server-wipe-restart.timer` (wipe day, 2 PM); on Minty `rust-server-watch.service` (user unit) |
| In-game commands | `/mymini`, `/fmini`, `/nomini` (minicopter); `/backpack` (144-slot backpack) |
| Files | `/var/lib/rust-server/` (game in `server/`, about 10 GB) |
| World save | `/var/lib/rust-server/server/server/rileys-10000x/` |
| Mod files | `/var/lib/rust-server/server/carbon/` (`plugins/`, `configs/`, `modules/`) |
| Secret | `/var/lib/rust-server/rcon-password` (made on first start, never in git) |
| Helper | `pkexec rust-rcon 'command'` sends one console command |
| Homepage | Infra group, "Rust server" card (no web page, so no status dot) |
| Needs | Facepunch recommends 12 GB RAM and 15 GB disk ([wiki](https://wiki.facepunch.com/rust/Creating-a-server)) |

## How it's set up

Source: `modules/gaming/rust-server.nix`. Turned on in `hosts/nixos/default.nix` with `my.gaming.rust-server.enable = true;`.

### When it runs

Riley's pick, Dec 28 2026: "Minty is the key. If Minty is not running Rust, it does not turn on." The server sat empty most of the time and was the biggest memory user on the desktop: 3.2 GB of RAM and 2.0 GB of swap, plus about a third of a CPU core, with nobody on it.

1. **You press Play in Steam on Minty.** `rust-server-watch` there looks at the process list every 2 seconds. It sees Steam's wrapper for Rust (`reaper SteamLaunch AppId=252490`), which is there before the game itself, so the server gets a head start. The launch option from Step 2 stays as it is.
2. **Minty tells the desktop.** It opens one SSH connection as `rileyt` to `rust-server-minty-open`, and sends a line every 15 seconds. Each line touches `/run/rust-server-minty/open`.
3. **The desktop starts the server.** `rust-server-minty.path` notices the file and starts the clock, `rust-server-minty.service`, which starts `rust-server`.
4. **You close Rust.** The lines stop. 2 minutes after the last one the clock saves the world and stops the server. Opening Rust again within the 2 minutes keeps it up.

Good to know:
- The clock runs on the desktop, so the server also stops if Minty crashes, sleeps or loses its network. A drop shorter than about 2 minutes changes nothing: Minty connects again by itself.
- Minty is the only key. A start any other way (the Start button on Minty, `systemctl start`) runs the same clock, and ends after 2 minutes if Rust isn't open on Minty.
- It counts whether **Rust** is open, not whether you're on this server. Playing on another server keeps this one up too.
- Other players don't keep it up.
- While the server is off, its world stands still: nothing smelts, grows or decays.
- What's running doesn't list a sleeping server as a problem, because the server no longer starts at boot. A crash still reaches your phone.

**Timing**, from the desktop's log: 37 seconds from start to `Server startup complete` when it updated under an hour ago; 55 and 67 seconds with the update check (Dec 26 and 27). Wipe day takes longer.

**Turn it on, once, on Minty**, after the desktop has deployed the change. In your Nix-forge clone:

```sh
git -C ~/Nix-forge pull
```

```sh
bash ~/Nix-forge/minty/rust-server-watch/install.sh
```

**Check:** it ends in `RESULT: OK`. Until this is done, nothing starts the server for longer than 2 minutes.

### The three steps at every start

1. **`rust-server-update`** (oneshot, as user `rust-server`):
   - First, downloads any plugin in the list that is missing from `carbon/plugins/` (from umod.org). This runs at every start, so a plugin added to the list arrives with the next deploy.
   - If it last succeeded under an hour ago, it skips the rest and logs `updated under an hour ago, skipping`. So a crash restart, or a quick redeploy, doesn't redo a full SteamCMD verify. The mark is the file `/var/lib/rust-server/updated-at`, written only when SteamCMD succeeds.
   - SteamCMD runs `+force_install_dir /var/lib/rust-server/server +login anonymous +app_update 258550 validate +quit`. App 258550 is the Rust dedicated server. No Steam account is needed.
   - Downloads Carbon's newest production build for Linux (`Carbon.Linux.Release.tar.gz` from Carbon's GitHub releases) and unpacks it over the game. Unpacking leaves `carbon/configs`, `carbon/plugins` and `carbon/data` alone.
   - The plugins are CraftingController, BetterLoot, QuickSmelt, SpawnHeli and Backpacks. A plugin that is already there is not replaced, so an update upstream does not change your server by surprise.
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

**Every stop saves first.** `rust-server-save` sends `server.save` over RCON, waits up to a minute for the game to log `Saving complete`, and only then tells the game to quit (SIGINT). Rust does not save on SIGINT: until Dec 28 2026 this guide said it did, but the log showed no save at a stop, so up to 10 minutes since the last autosave were lost. A stop while the map is still loading skips the save, so a half-loaded world never replaces the good one.

### The rates

Riley's pick: "everything 10000x, absolutely everything", smelting included.

| What | Where it's set | Value |
|---|---|---|
| Gathering (trees, nodes, animals) | Carbon module Gather Manager, `Gather`, every entry | 10000 |
| BetterLoot's own gather totals | BetterLoot, `carbon/data/BetterLoot/GatherRates.json`, every `Override …` switch | false, and every `Gather Multiplier` 1. Otherwise BetterLoot's per-tree totals beat Gather Manager |
| Picking up (hemp, stones on the ground) | Gather Manager, `Pickup`, every entry | 10000 |
| Quarries | Gather Manager, `Quarry`, every entry | 10000 |
| Excavator | Gather Manager, `Excavator`, every entry | 10000 |
| Stack sizes | Carbon module Stack Manager, `Items` (one line per item) and `GlobalMultiplier` 1 | 500,000,000 for every item that stacks in vanilla. Anything that stacks to 1 (guns, tools, clothes, armor) stays 1. Water stays on Carbon's blacklist |
| Crafting | CraftingController, `Default crafting rate multiplier…` | 0 = instant. Faster than instant doesn't exist |
| Loot amounts | BetterLoot, `Loot Multiplier` | 10000 |
| Scrap in loot | BetterLoot, `Scrap Multipler` (their spelling) | 10000 |
| Blueprints in loot | BetterLoot, `Blueprint Weight` | 1.0, its maximum. It's a weight between 0 and 1, so 10000x isn't possible |
| Smelting speed | Quick Smelt, `Speed Multipliers` `global` | 10000 |
| Smelting output | Quick Smelt, `Output Multipliers` `global` `global` | 10000 |
| Quick Smelt for everyone | Quick Smelt, `Use Permission` | false (no permission needed) |

Fuel stays vanilla per item smelted. Quick Smelt's speed setting makes the furnace tick faster, and fuel drains once per tick, so fuel goes 10000x faster per second but buys the same amount of smelting. The two fuel settings are left at 1.

**Which items get 500,000,000** (Riley's pick, Dec 8 2026): the first time Stack Manager runs, it writes every item's vanilla stack size to `carbon/modules/StackManager/data.json`. `rust-server-rates` gives every item listed there above 1 its own `Items` line at 500,000,000. Until that file exists, stacks stay at the old 10000x multiplier. A stack is a 32-bit number in Rust (max about 2.1 billion), so 500,000,000 fits.

### The extras (added Dec 8 2026, each one Riley's pick)

| What | Plugin | Setting |
|---|---|---|
| `/mymini` spawns a minicopter by you; `/fmini` brings yours to you; `/nomini` removes it | Spawn Heli (SpooksAU, uMod) | Every 10 seconds, 1000 low grade fuel in the tank, decays like any minicopter (`Default cooldown (seconds)` 10, `Default fuel amount` 1000) |
| `/backpack` opens your backpack (also a button by your belt) | Backpacks (WhiteThunder, uMod) | 144 slots (3 pages of 48), kept when you die (`backpacks.size.144`, `backpacks.keepondeath`). Not cleared on wipe (the plugin's default) |
| More barrels and crates | none | Skipped. No plugin was found that only adds barrels, and Rust's `spawn.*` density settings are undocumented and touch ores and trees too |

Every player gets the permissions through Carbon's `default` group: `spawnheli.minicopter.spawn`, `.fetch`, `.despawn`, `backpacks.use`, `backpacks.gui`, `backpacks.size.144`, `backpacks.keepondeath`.

Gather and stack changes force the server's Modded tag. That doesn't matter here, because a tailnet-only server is not on the public list.

**How the values get there.** Carbon and each plugin write their own config file, with default values, the first time they load. `rust-server-rates` edits only keys that already exist in those files, so a renamed key upstream is skipped instead of adding junk. Carbon reads a file only when it loads that module or plugin, so an edit counts only after a reload:
- **Before each start:** `rust-server-rates` edits the files.
- **After each start:** `rust-server-apply` waits for the game's `Server startup complete` line (up to 40 minutes), edits the files again, then over RCON reloads both Carbon modules (`c.loadmodule`, then `c.setmodule … 1` to switch one on if it's off), reloads the five plugins (`c.reload`), grants the plugin permissions and logs the two modules' on/off state and hook fire counts.
- **While it runs:** `rust-server-rates.path` notices a changed file (a plugin writing its first config, say), puts the values in and reloads only what changed. It never restarts the server.

Before Dec 8 2026 the server restarted itself to load new values, and the RCON reloads didn't exist because RCON was off (see Troubleshooting).

**Why gather was 1x.** BetterLoot doesn't only do loot. Its `GatherRates.json` sets the total a whole tree, ore node or pickup gives, per tool ("Override Gather Amounts", on by default for trees and nodes; a tree with a rock is 400 wood in its defaults). Its setting `Stand down gather rates if other gather plugins are loaded` looks for a plugin named GatherManager, but here Gather Manager is a Carbon module, not a plugin, so BetterLoot most likely never stands down (an inference: that part of its code wasn't readable). `rust-server-rates` now turns every BetterLoot override off and sets its multipliers to 1, so Gather Manager alone sets gather. Loot tables are in a different file and aren't touched. Confirmed Dec 8: a rock hit on a tree went from 5 wood to 50,000.

## Use

### Step 1: First start

**Do:** open Rust on Minty. (Before Dec 28 2026 the server started by itself after the deploy.)

**What and why:** the first start downloads about 10 GB and generates a 3000 map, then `rust-server-apply` loads the rates without a restart. Expect 20 to 40 minutes before you can join.

**Check:**

```sh
systemctl status rust-server-update rust-server --no-pager
```

```sh
journalctl -u rust-server-update -u rust-server -u rust-server-apply -f
```

Done when the log shows `Server startup complete`, then `rust-server-apply` prints a module table with `GatherManager` and `StackManager` both `True`.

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

### Step 3: Make yourself owner (admin)

Owner gives you the admin commands in the F1 console: give yourself items, fly (noclip), teleport, set the time, god mode, kick and ban. Owners are set in Nix-forge, so they survive restarts and wipes.

**Do:** find your SteamID64. In the Steam app, click your name at the top right, then **Account details**. It's the 17-digit number starting with 7656 under your account name. Then add it to the `owners` list in `modules/gaming/rust-server.nix`:

```nix
owners = [
  { id = "7656XXXXXXXXXXXXX"; name = "Riley"; }
];
```

Merge it, and once the desktop has deployed it, restart the server and join again:

```sh
pkexec systemctl restart rust-server
```

**What and why:** before each start, `rust-server-prepare` rewrites every `ownerid` line in `users.cfg` from that list, and Rust reads `users.cfg` when it starts. Bans and moderators in that file are kept. An owner added by hand with RCON (`ownerid …` then `server.writecfg`) is removed at the next start, so the Nix list is the one place owners come from. A wrong id (not 17 digits starting 7656) stops the rebuild with a message saying so.

**Check:** in game press F1 and type `noclip`. If you start flying, you're owner; type `noclip` again to stop. (`ownerid` on its own doesn't list owners: it prints "this doesnt appear to be a 64 bit steam id : 0".) On the desktop, the owner lines the server read:

```sh
pkexec grep ownerid /var/lib/rust-server/server/server/rileys-10000x/cfg/users.cfg
```

### Step 4: Let a friend in

The server is only on while Rust is open on **your** Minty. If you close Rust, a friend who is still playing is dropped 2 minutes later.

**Do:** in the Tailscale admin console, open the desktop (`nixos`) and choose **Share**. Send the link to your friend. They need their own Tailscale account and the Tailscale app.

**What and why:** sharing gives them this one machine, not your whole tailnet, and doesn't add them as a user. To limit them to the game port, add a grant to the tailnet policy for `autogroup:shared` with only `udp:28015` and `udp:28017`.

**Check:** they run `client.connect 100.84.132.3:28015` and join. A friend on Windows can join with the normal launcher; a friend on Linux needs the launch option from Step 2.

## Day to day

| Task | Command |
|---|---|
| Who's on | `pkexec rust-rcon 'status'` |
| Say something in chat | `pkexec rust-rcon 'say Server restarts in 5 minutes'` |
| Save now | `pkexec rust-rcon 'server.save'` |
| Restart | `pkexec systemctl restart rust-server` (installs Rust and Carbon updates too, unless it updated under an hour ago; missing plugins download either way) |
| Restart and force an update | `pkexec systemctl start rust-server-wipe-restart` (same as wipe day; does nothing if the server is stopped) |
| Stop | `pkexec systemctl stop rust-server`. It stays off until Rust has been closed for 2 minutes and is opened again |
| Start without Minty | `pkexec systemctl start rust-server` runs it for 2 minutes only; it needs Rust open on Minty to stay up |
| Is Minty watching | on Minty: `journalctl --user -u rust-server-watch -n 20 --no-pager` |
| Did the last stop save | `journalctl -u rust-server -n 200 --no-pager \| grep -E "Saving complete\|rust-server-save"` |
| Why it started or stopped | `journalctl -u rust-server-minty -n 20 --no-pager` |
| Turn the server off for good | set `my.gaming.rust-server.enable = false;` (files stay) |
| List plugins | `pkexec rust-rcon 'c.plugins'` |
| List Carbon modules | `pkexec rust-rcon 'c.modules'` |
| Did the after-start reload work | `pkexec journalctl -u rust-server-apply -n 80 --no-pager` (ends with a table: `GatherManager` and `StackManager` `True`) |
| Live log | `journalctl -u rust-server -f` |

`rust-rcon` reads the password itself, so it needs `pkexec`. It talks to `127.0.0.1:28016` and prints only the reply to your command.

Any WebRCON tool also works from a tailnet device: address `100.84.132.3`, port `28016`, and the password from:

```sh
pkexec cat /var/lib/rust-server/rcon-password
```

## Wipes and the map seed

Riley's pick: Facepunch's monthly forced wipe only. There is no extra wipe timer.

- Facepunch's forced wipe is the first Thursday of each month, around 1 PM Central. The update changes the save format, so the old map and blueprints stop loading.
- The server only picks up an update when it restarts. So `rust-server-wipe-restart.timer` restarts it on wipe day, the first Thursday of the month at 2 PM Central (Riley's pick, Dec 8 2026). The restart clears the one-hour mark and runs `rust-server-update` first, which installs the new Rust build and Carbon's matching one. If the server is stopped at that time, which is usual now that it only runs with Rust open on Minty, it stays stopped: your next start installs the update and makes the new map, so that start takes longer.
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
- **The 2 minutes:** set `my.gaming.rust-server.stopAfter` (seconds) in `hosts/nixos/default.nix`. Keep it above 60, or a short network drop could stop the server mid-game.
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
| The server doesn't start when you open Rust | On Minty: `systemctl --user status rust-server-watch --no-pager` and its log (Day to day) | Not running: `bash minty/rust-server-watch/install.sh`. Log says the connection ended: check Tailscale on both computers, then `ssh rileyt@nixos.taile9f484.ts.net rust-server-minty-open </dev/null` on Minty should end quietly |
| The first connect fails | `journalctl -u rust-server -n 5 --no-pager` | The server needs 40 to 70 seconds from opening Rust. Wait for `Server startup complete`, then connect again |
| "Wrong version" after a Thursday | Facepunch updated after the 2 PM restart, or mid-month | `pkexec systemctl start rust-server-wipe-restart` |
| Rates are 1x (5 wood a rock hit) | `journalctl -u rust-server-apply -n 40` | The module table should show `GatherManager` `True` with a fire count after you hit a tree. `False`: run `pkexec rust-rcon 'c.setmodule GatherManager 1'`. A line `could not read`: the file was mid-write, restart once. Also `grep -c '"Override Gather Amounts": true' /var/lib/rust-server/server/carbon/data/BetterLoot/GatherRates.json` should print 0; if not, BetterLoot is setting gather (see "Why gather was 1x") |
| `rust-rcon` says `Connection refused` | `journalctl -u rust-server -b \| grep -i 'rcon'` | `RCON password is very insecure, RCON is disabled` means the game got no password. It's passed on the start line (`+rcon.password`), because Rust sets up RCON before it reads `server.cfg`. The journal drops any line with `rcon.password` in it, so the password never lands in the log |
| `/mymini` or `/backpack` says no permission | `pkexec rust-rcon 'c.show group default'` | `pkexec systemctl restart rust-server-apply` grants them again |
| `rust-server-apply` says `Couldn't grant permission - permission does not exist` or `Plugin … was not found` | `ls /var/lib/rust-server/server/carbon/plugins` | The plugin isn't loaded. No `.cs` file: the download didn't run (Dec 8: it used to be skipped within an hour of the last update) or failed; restart the server. File there: look for `Failed compiling` in the game log |
| Rust won't open, or stops at Easy Anti-Cheat | Steam, Rust, **Properties**, **Launch Options** | Paste the launch option from Step 2 |
| Kicked on join with an anti-cheat or authentication message | `journalctl -u rust-server \| grep -i -E 'secure\|encryption\|eac'` | The server must start with `server.secure 0` and `server.encryption 0`; check the start line in `systemctl cat rust-server` |
| A plugin says `Failed compiling` | `journalctl -u rust-server \| grep -A3 'Failed compiling'` | Facepunch removed something it uses. Look for a newer version on uMod, or add a patch like the two in `rust-server-prepare` |
| A plugin is missing | `ls /var/lib/rust-server/server/carbon/plugins` | The download failed; `pkexec systemctl start rust-server-wipe-restart` tries again |
| Carbon didn't load | `journalctl -u rust-server | grep -i carbon` | Carbon may lag a Rust update by hours; restart later |
| Out of memory | `free -h` | Facepunch recommends 12 GB; a 3000 map uses less, but not much |
| Update unit fails | `journalctl -u rust-server-update -n 80` | SteamCMD retries next start; the game still starts on the old build |
| `rust-server` shows `failed` and `start-limit-hit` | `journalctl -u rust-server -n 80` | The game failed to start 5 times in 15 minutes, so systemd stopped trying. Fix the cause in the log, then `pkexec systemctl reset-failed rust-server` and `pkexec systemctl start rust-server` |

## Remove

1. On Minty, turn the watcher off and delete its two files:

   ```sh
   systemctl --user disable --now rust-server-watch.service
   ```

   ```sh
   rm ~/.config/systemd/user/rust-server-watch.service ~/.local/lib/rust-server-watch/rust_server_watch.py
   ```

2. Set `my.gaming.rust-server.enable = false;` in `hosts/nixos/default.nix` and merge. The units, the firewall rules and the Homepage card go with it (the card is in `rust-server.nix`).
3. The files stay in `/var/lib/rust-server`. Deleting them deletes the world and the RCON password; ask first.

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

- RCON was off on the desktop: the log said `RCON password is very insecure, RCON is disabled`, and `rust-rcon` got `Connection refused`. The password was in `server.cfg`, which Rust reads after it sets up RCON. It's now on the start line and `server.cfg` is no longer written.
- Gather stayed 1x in game with `"Enabled": true` and every `"*"` at 10000 in its file (Riley's checks, Dec 8). Carbon's source (Dec 3 2026) shows it reads module files only at load, and its Gather Manager code multiplies correctly, so the cause wasn't found from the source.

Checked in the cloud for the Dec 8 extras PR:
- `rust-server-rates` builds (shellcheck passes). Run on sample files: before-start mode set gather to 10000, the minicopter to 10 s and 1000 fuel, and kept stacks at 10000x while `data.json` was missing; after-start mode granted the 7 permissions, reloaded both modules and the 5 plugins and printed the module lines; with a `data.json` of wood 1000, AK 1, hazmat 1, rifle ammo 128 and water 1000, live mode set wood, scrap and rifle ammo to 500,000,000, left the AK and hazmat out, skipped water (blacklisted) and reloaded only Stack Manager; a second live run changed and reloaded nothing; with the server stopped it only edited the files; with RCON failing it logged each failed command and still exited 0.
- The Spawn Heli (3.2.2), Backpacks (3.17.10) and BetterLoot files on uMod were fetched and are plugin source. The setting keys and permission names come from Spawn Heli 3.1.1 (GitHub) and Backpacks 3.17.10 source.
- The start line now ends with `+rcon.password "$(cat /var/lib/rust-server/rcon-password)"`; the unit has `LogFilterPatterns=~rcon\.password` (systemd 260 on NixOS 26.05).

Dec 8, after the extras PR went live (Riley's `journalctl -u rust-server-apply` paste):
- Both modules showed `True`. Spawn Heli and Backpacks were `not found` and all 7 grants failed with `permission does not exist`: the two plugin files were never downloaded, because the update step skipped everything within an hour of the last update (PR 88 had deployed 45 minutes earlier). The download now runs before that check, and the grants now come after the reloads.
- BetterLoot loaded its `GatherRates` file, which is how its gather overrides were found (from its uMod page: "Node sections currently initialize with gather overrides enabled").

Checked in the cloud for the fix: the rates script builds (shellcheck passes); on a sample `GatherRates.json` it set every `Override …` switch to false and each `Gather Multiplier` to 1, left other keys alone, and a second run changed nothing; after-start mode reloads first and grants after. The update step's text passes `bash -n` (it can't be built in the cloud).

Confirmed on the desktop and in game, Dec 8 2026 (Riley):
- Joining with the Step 2 launch option works, so Easy Anti-Cheat off works.
- A rock hit on a tree gives 50,000 wood (it was 5 before turning BetterLoot's gather overrides off).
- Spawn Heli 3.2.2 and Backpacks 3.17.10 compile and load under Carbon (`rust-server-apply` log, 3:25 PM).
- `/mymini` and `/backpack` work, and items in the backpack stay after dying.
- Owner from the `owners` list (Step 3, PR 96): after the deploy, `noclip` in F1 works (Riley, 3:46 PM).

Not yet run on the desktop:
- The 500,000,000 stacks in game.
- Whether `LogFilterPatterns` also drops the game's own stdout lines (it should: journald filters every message from the unit). Check with `journalctl -u rust-server -b | grep -c rcon.password`, which should print 0.
- Whether `server.eac` is still a real convar (hosting guides set it; a uMod post says it was removed). Joining works either way.
- The other 10000x values in game (loot, scrap, smelting, crafting).
- Quick Smelt at 10000x speed (no cap in its code, but untested this high), and why CraftingController and QuickSmelt wrote no config.
- The wipe-day timer was checked with `systemd-analyze calendar` (next: Thu Jan 7 2027, 2 PM CST), not run.
- The password is on the game's command line, so any local account can see it with `ps`. The desktop has one user, and RCON is open on the tailnet only.

Dec 28 2026, for "only while Rust is open on Minty":
- In a test machine (`checks/rust-server-minty.nix`), with a stand-in for the game and a 12-second limit: off after a boot; starts at Minty's first line; stays up past the limit while the lines come; stops after the limit once they end; starts again; a Stop by hand holds; a start without Minty ends by itself; every stop saves before the game is told to quit, except while the map loads; a crash is not held up; nothing is left failed.
- The watcher's own tests (`checks/rust-server-watch.nix`), with a made-up process list and a stand-in for SSH.
- On Minty, run by hand and not installed: with MX Bikes open and its app ID in place of Rust's, it saw the game and its lines reached the desktop over the real SSH connection, about 16 seconds apart. With Rust closed it stayed quiet. One look takes about 7 ms of CPU.
- The desktop's whole system builds with the change.

- Live on the desktop, Dec 28 2026 at 7:31 PM: the deploy restarted the real server, it took 61 seconds to load, and the clock stopped it after 2 minutes with nothing failed. Installed on Minty the same evening.

Not tested yet: opening Rust itself on Minty, how long Rust's client keeps trying while the server loads, and a Minty crash mid-game.

## History

| Date | PR | What changed |
|---|---|---|
| Dec 8 2026 | 71 | Server added and first start fixed (`carbon.sh` started with `bash`) |
| Dec 8 2026 | 76 | CraftingController and Quick Smelt patched to compile under Carbon; the rates step waits for `Server startup complete` |
| Dec 8 2026 | 88 | Easy Anti-Cheat off on the server; Linux launch option in Step 2 |
| Dec 8 2026 | 94 | `/mymini`, 144-slot `/backpack`, 500,000,000 stacks, RCON fixed (password on the start line), `rust-server-apply` reloads after each start; barrels left vanilla |
| Dec 8 2026 | 95 | New plugins download even within the hour; grants after reloads; BetterLoot's gather overrides off (gather now 10000x) |
| Dec 8 2026 | 96 | Owners set in Nix-forge (Step 3); guide brought up to date |
| Dec 8 2026 | this one | Step 3's owner check fixed (`noclip`, not bare `ownerid`) |
| Dec 28 2026 | 178 | Runs only while Rust is open on Minty; stops 2 minutes after |
| Dec 28 2026 | this one | Saves the world before every stop |
