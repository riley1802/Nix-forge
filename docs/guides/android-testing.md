# Android app testing

**Device:** NixOS desktop (`nixos`) · **Module:** `modules/dev/android-testing.nix` · **Last checked:** 2026-12-06

A full Android testing kit on the desktop: one Android SDK, a test emulator (`cassini-test`), Android Studio, Maestro, mobile-mcp and scrcpy. It lets you and the coding agents (Claude Code, Cursor, `agy`, and Qwen Code on Qwen3.6; see [Qwen Code](qwen-code.md)) build, install, tap through and debug Cassini, Ledger Rush or any app on the emulator or the Fold 7 on a USB cable.

## At a glance
| | |
|---|---|
| Address | none (tools on the desktop) |
| Local port | none set by the module (the emulator appears in `adb` as `emulator-5554` per the testing guide) |
| Unit | none (commands you run: `android-emu`, `android-agents-setup`) |
| Config | `modules/dev/android-testing.nix`, `modules/dev/android-testing-guide.md`, `/etc/android-testing/mcp-servers.json` |
| Data | `~/.android/avd/cassini-test.avd` (the emulator), `~/.local/state/android-emu.log` |
| Secrets | none (the overnight agent's phone-tools key is a public key in `hosts/nixos/default.nix`; its private half stays on Minty) |
| From Minty | daytime agents there reach these tools with the phone-tools key; see [Night tests from Minty](#night-tests-from-minty). The overnight agent runs on the desktop and has its own key |

## How it's set up

Sources: `modules/dev/android-testing.nix`, `modules/dev/android-testing-guide.md`, `modules/core/overlays.nix`, README "Android app testing (dev/android-testing)".

- One SDK, built by Nix: platform tools, emulator, API 36 platform, the `system-images;android-36;google_apis;x86_64` image, build tools 35.0.0 and 36.0.0. Linked at `/etc/android-sdk`.
- Environment variables for every login: `ANDROID_HOME` and `ANDROID_SDK_ROOT` = `/etc/android-sdk`; `ADB` = `/etc/android-sdk/platform-tools/adb` (so scrcpy and Maestro share one adb server); `GRADLE_OPTS` points Gradle at the SDK's `aapt2` from build tools 36.0.0, because Gradle's own download does not run on NixOS.
- Installed programs: the SDK, `android-studio` wired to that SDK, `maestro` (2.11.0 from the unstable pin), `scrcpy`, `jdk17`, `android-emu`, `android-agents-setup`.
- mobile-mcp is not in nixpkgs; it runs through `npx` pinned to `@mobilenext/mobile-mcp@1.0.21`.
- `/etc/android-testing/GUIDE.md` is the testing guide for agents (also copied into `~/.claude/skills/android-ui-testing/SKILL.md` by `android-agents-setup`). `/etc/android-testing/mcp-servers.json` holds the two MCP server entries, `maestro` and `mobile`.
- `rileyt` is added to the `kvm` group for the emulator.
- USB: NixOS 26.05 removed `programs.adb`; systemd's uaccess rules give the logged-in user the phone. No wireless debugging.
- Turning the module on accepts Google's Android SDK licence (`nixpkgs.config.android_sdk.accept_license = true`).
- `android-remote-gate` and `my.dev.android-testing.remoteAgentKeys`: SSH keys listed there may use the phone tools and nothing else. Each is written into `rileyt`'s authorized keys as `command="…/android-remote-gate",restrict ssh-ed25519 …`, so sshd runs the gate whatever the key asks for, with no shell, no terminal and no forwarding. It is not a sandbox, though: a Maestro flow can read any file of `rileyt`'s, so treat these keys as able to read your files. The one key today is the overnight agent's (`overnight-phone`, Dec 8 2026).

## Hook it up

1. Log out and back in once after the module first switched on.
   Why: the `kvm` group only applies to new logins, and the emulator needs `/dev/kvm`.
   ```sh
   id -nG
   ```
   Check: the list includes `kvm`.

2. Register the test tools with the coding agents.
   Why: gives Claude Code, Cursor, `agy` and Qwen Code the `mobile` and `maestro` MCP servers, and Claude Code and Qwen Code the testing skill.
   ```sh
   android-agents-setup
   ```
   It merges into `~/.cursor/mcp.json` and `~/.gemini/config/mcp_config.json` (keeping a `.bak` copy and every other entry), runs `claude mcp add-json --scope user` for both servers, and installs `~/.claude/skills/android-ui-testing/SKILL.md`. Run it again after any change to the module.
   Check: it ends with `RESULT: done. Restart Cursor and agy so they load the new servers.`, then restart Cursor and `agy`.

3. Connect the Fold 7 (optional).
   Why: for what the emulator cannot show (cover screen, folding, passkeys, real mic).
   Plug it in with USB, turn on USB debugging on the phone (Settings, Developer options), and accept the "Allow USB debugging" prompt on the phone.
   ```sh
   adb devices
   ```
   Check: the phone's serial shows with the word `device` (not `unauthorized`).

## Use it

1. Start the emulator.
   ```sh
   android-emu start
   ```
   Headless by default; `android-emu start --window` shows its window. The first start creates `cassini-test` (foldable profile `pixel_9_pro_fold` or `pixel_fold` if the SDK has one, else `pixel_8`; 4 GB RAM, 4 cores, 8 GB data). It renders on the CPU (SwiftShader), so it uses no GPU memory. It gives up after 5 minutes.
   Check: it prints `Booted: emulator-NNNN (log: ...)`.

2. Watch a device on the desktop.
   ```sh
   scrcpy -s emulator-5554
   ```
   Check: a window mirrors the screen. Use the phone's serial from `adb devices` for the Fold.

3. Build and install an app (in the app's repo).
   ```sh
   ./gradlew assembleDebug
   ```
   ```sh
   adb -s SERIAL install -r path/to/app.apk
   ```
   Check: `Success`. `-r` keeps the app's data.

4. Read errors.
   ```sh
   adb -s SERIAL logcat -d -v time '*:E'
   ```

5. Run saved Maestro flows (in the app's repo).
   ```sh
   maestro test .maestro/
   ```
   Check: every flow passes.

6. Stop the emulator.
   ```sh
   android-emu stop
   ```
   Check: `Stopped emulator-NNNN`.

7. Start fresh: `android-emu stop`, then `android-emu reset` deletes the emulator; the next `start` makes a new one.

Rules for the agents on the real Fold (never uninstall, clear data, send, pay or change settings without your yes) are in `/etc/android-testing/GUIDE.md`.

## Night tests from Minty

**Dec 13, 2026:** the night's work moved to OpenHands on this desktop. Its container reaches these tools through the same gate with its own key, made by `openhands-phone-key.service`, where only a fixed list of mobile-mcp tools gets through (no uninstall, no wipe) and Maestro is refused: see [Screen tests](overnight-agent.md#screen-tests). What follows still works for daytime sessions on Minty; the Qwen Code night settings in it are no longer used.

The [overnight agent](overnight-agent.md) on Minty tested Android apps on this desktop's emulator, and on the Fold only when it happens to be plugged in. Your picks, Dec 8 2026: the emulator runs on the desktop; the Fold too, but only when it's connected (the agent never asks you to plug it in); the agent signs in with its own phone-tools key, not Minty's full login.

How it fits together:
```
Minty (overnight agent, Qwen Code)
  phone-tools … / the mobile and maestro MCP servers
    → ssh -i ~/.ssh/overnight-phone rileyt@nixos.taile9f484.ts.net <request>
      → desktop sshd sees the phone-tools key → runs android-remote-gate
        → mobile-mcp, Maestro, android-emu, adb (emulator-5554, the Fold)
```

What the gate allows (anything else gets a usage message and exit code 2):

| Request | What runs on the desktop |
|---|---|
| `mobile` | the mobile-mcp server (stdio), same version as the desktop's own |
| `maestro` | `maestro mcp` (stdio) |
| `devices` | `adb devices -l` |
| `emu start`, `emu stop`, `emu status`, `emu reset` | `android-emu` with that word (headless; `reset` refuses while it runs) |
| `put-apk NAME.apk` | saves the APK sent on stdin to `~/.local/share/android-remote/inbox/NAME.apk` and prints that path. 500 MB at most; files older than 3 days are removed |
| `logcat SERIAL` / `logcat SERIAL crash` | the device's last 3,000 log lines, or its crash log |

On Minty (all in `minty/overnight-agent/`, put in place by its `install.sh`):
- `~/.ssh/overnight-phone`: the phone-tools key. You made it on Dec 8 2026.
- `~/.local/bin/phone-tools`: the agent's command for the gate (`phone-tools devices`, `phone-tools emu start`, `phone-tools put-apk app/build/outputs/apk/debug/app-debug.apk`, …). It offers only that key (`IdentitiesOnly=yes`), so it can never fall back to Minty's full login.
- `~/.config/overnight-agent/qwen-home/settings.json`: the `mobile` and `maestro` MCP servers, each an `ssh` to the gate. Allowed without the night-time check: every `mobile` and `maestro` tool and `Bash(phone-tools *)`. Always refused: `mobile_uninstall_app`, `mobile_clear_app_data` and mobile-mcp's four cloud-device tools.
- The agent's rules are the `android-tooling` skill (`agent-skills/skills/android-tooling/SKILL.md`, linked into `~/.qwen/skills` by `minty/agent-skills/link-skills.sh`): emulator first, the Fold only if it is listed, never ask you to plug it in, nothing on the Fold beyond installing a newer build of the app under test. The overnight agent's own skill tells it to stop the emulator when done.
- The night script stops the emulator after the last task, in case a task left it running.

### Set it up (once, after the merge)

1. Wait for the desktop to deploy the merge.
   Why: the desktop has to know the phone-tools key before Minty can use it.
   Check: GitHub shows `deploy/desktop` green on the merge commit.

2. On Minty, update Nix-forge and run the overnight agent's installer again.
   Why: puts `phone-tools` and the new settings in place. It asks for your password once (pkexec), for the system timer, the same as before.
   ```sh
   cd ~/Nix-forge && git pull && bash minty/overnight-agent/install.sh
   ```
   Check: near the end it prints `OK   phone-tools key ~/.ssh/overnight-phone` and `OK   phone-tools reaches the desktop: N device(s)`.

3. On Minty, try the key by hand.
   Why: proves the key works and gets nothing else.
   ```sh
   phone-tools emu start && phone-tools devices && phone-tools emu stop
   ```
   Check: `Booted: emulator-5554`, then a list with `emulator-5554 device`, then `Stopped emulator-5554`. And this must be refused:
   ```sh
   ssh -i ~/.ssh/overnight-phone -o IdentitiesOnly=yes rileyt@nixos.taile9f484.ts.net id
   ```
   Check: `This key only runs the phone tools.` and no `uid=` line.

### Change it

- Another key: add its public line to `my.dev.android-testing.remoteAgentKeys` in `hosts/nixos/default.nix`.
- Take the agent's access away: remove the line from that list (and delete `~/.ssh/overnight-phone*` on Minty).
- What the agent may do: the gate is `android-remote-gate` in `modules/dev/android-testing.nix`; the allow and deny lists are in `minty/overnight-agent/qwen-home/settings.json`; the rules are in `agent-skills/skills/android-tooling/SKILL.md`.

### When it goes wrong

**`phone-tools` says `Permission denied (publickey)`**
- Cause: the desktop hasn't deployed the key yet, or the key on Minty isn't the one in `hosts/nixos/default.nix`.
- Check: on Minty `cat ~/.ssh/overnight-phone.pub`, and compare with `remoteAgentKeys`.

**`phone-tools` hangs or times out**
- Cause: the desktop is off, asleep or off the tailnet.
- Check: `tailscale ping nixos` on Minty.

**`emu start` fails at night but works by hand**
- Check: on the desktop `tail -n 40 ~/.local/state/android-emu.log`.

**The emulator is still running in the morning**
- Fix: `android-emu stop` on the desktop, or `phone-tools emu stop` on Minty.

## Start, stop, restart

There is no service. The emulator is the only thing that runs:
```sh
android-emu start
```
```sh
android-emu stop
```
```sh
android-emu status
```
`status` prints `Not running.` or `emulator-NNNN booted=1`. To restart the adb server if a device is stuck:
```sh
adb kill-server
adb start-server
```

## Health and logs

```sh
android-emu status
```
```sh
adb devices
```
```sh
echo "$ANDROID_HOME"
```
```sh
ls /etc/android-sdk
```
```sh
ls -l /dev/kvm
```
```sh
maestro --version
```
```sh
scrcpy --version
```
```sh
tail -n 40 ~/.local/state/android-emu.log
```
```sh
claude mcp list
```
The last one lists Claude Code's MCP servers; `maestro` and `mobile` should be there after `android-agents-setup`.

## Turn it on or off for good

The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md); the `nixctl` commands are in [nixctl](nixctl.md).

The line is `my.dev.android-testing.enable = true;` in `hosts/nixos/default.nix`.

1. Go to the repo on `staging`.
   ```sh
   cd /etc/nixos
   git switch staging
   git pull
   ```
2. Flip the line.
   ```sh
   nixctl disable dev/android-testing
   ```
   (Back on: `nixctl enable dev/android-testing`.)
3. Check the config.
   ```sh
   nixctl check
   ```
   Check: `RESULT: OK`.
4. Commit and push.
   ```sh
   git commit -am "android-testing: turn off"
   git push
   ```
   Why: `check.yml` builds on runner `nixos`, `promote` moves `main`, Comin switches within about 60 seconds.
   Check: `ls /etc/android-sdk` fails after the switch (or lists the SDK when turning on).

## Change its settings

All in `modules/dev/android-testing.nix`, then the same commit and push flow:
- New API level or SDK part: `apiLevel`, `buildToolsVersion` and the `composeAndroidPackages` block. Studio's SDK Manager cannot change this SDK (it is read-only in the Nix store).
- mobile-mcp version: `mobileMcpVersion`.
- Emulator size: the `hw.ramSize`, `hw.cpu.ncore`, `disk.dataPartition.size` lines in `android-emu`. They apply when the emulator is created, so `android-emu reset` after the change.
- Agent rules: `modules/dev/android-testing-guide.md`, then run `android-agents-setup` again.

## Troubleshooting

**`android-emu start` says "No access to /dev/kvm"**
- Cause: your login session started before you were added to `kvm`.
- Check: `id -nG` (no `kvm`), `ls -l /dev/kvm`.
- Fix: log out and back in.

**The emulator exits or does not boot within 5 minutes**
- Cause: shown in its log.
- Check:
  ```sh
  tail -n 40 ~/.local/state/android-emu.log
  ```
- Fix: `android-emu reset`, then `android-emu start --window` to watch it.

**The Fold shows as `unauthorized` or not at all**
- Cause: USB debugging not allowed on the phone, or a charge-only cable.
- Check: `adb devices`.
- Fix: accept the prompt on the phone; try another cable.

**A Gradle build fails on `aapt2`**
- Cause: the shell does not have `GRADLE_OPTS` (for example an old terminal from before the switch).
- Check: `echo "$GRADLE_OPTS"`.
- Fix: open a new terminal.

**An agent does not see the `mobile` or `maestro` tools**
- Fix: run `android-agents-setup` again and restart that agent.

## Remove it

Turn it off as above. The SDK, Studio and the tools leave the system. Your emulator in `~/.android/avd/`, its log, the agents' MCP entries (`~/.cursor/mcp.json`, `~/.gemini/config/mcp_config.json`, Claude Code's user config) and the skill folder stay; the MCP entries then point at programs that are gone, so remove them by hand if you want (`claude mcp remove --scope user maestro`, same for `mobile`). Turning it back on and running `android-agents-setup` restores everything.

## Tested
**Night tests from Minty, Dec 8 2026, in the cloud (not on the desktop or Minty):** the gate script, with stand-ins for `adb`, `android-emu` and the two servers, passes shellcheck; it ran `devices`, `emu start`, `emu status`, `logcat SERIAL` and `logcat SERIAL crash`, saved a 1,000-byte APK to the inbox, and refused `bash`, `rm -rf /`, `emu start; id`, `logcat $(id)`, `put-apk ../evil.apk`, `put-apk x.sh` and an empty upload. `phone-tools` reached it through a stand-in `ssh`. The Qwen Code allow and deny lists were checked with 0.29.6 in headless auto mode (details in [Overnight agent](overnight-agent.md#tested)). Not tested yet: the real SSH login with the key, the emulator starting over SSH and staying up after the session closes, and mobile-mcp and Maestro over SSH.

Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
