# Claude Code Remote Control

**Devices:** NixOS desktop (`nixos`), Minty · **Module:** `modules/agents/claude-remote.nix` (desktop) · **Last checked:** 2026-12-24

An always-on `claude remote-control` server on the desktop, so Riley's Claude chats can open Claude Code sessions here at any time to read, edit, run and debug things. Sessions start in `~/duet-work`.

## At a glance
| | |
|---|---|
| Address | none (it connects out to Claude; sessions are started from Claude chats) |
| Local port | none |
| Unit | `claude-remote-control.service` (a user unit: use `systemctl --user`) |
| Config | `modules/agents/claude-remote.nix` |
| Data | `~/duet-work` (where sessions start) |
| Secrets | `~/.claude/.credentials.json` (the Claude sign-in, made by `claude` itself; never in the repo) |

## Desktop

### How it's set up

Sources: `modules/agents/claude-remote.nix`, `modules/system/overlays.nix`, `hosts/nixos/default.nix`, README "Claude Code Remote Control (agents/claude-remote)".

- `claude-code` 2.1.358: the unstable pin's package (2.1.311 there) with a newer release manifest, in `modules/system/overlays.nix`. Remote Control from Claude chats needs 2.1.302 or newer; 26.05 has 2.1.223.
- `~/duet-work` is made at boot (owner `rileyt`, mode 0755). The folder name is the option `my.agents.claude-remote.folder` (default `duet-work`, the same name Minty uses).
- `users.users.rileyt.linger = true`: your user services start at boot, without a login.
- User service `claude-remote-control`:
  - runs `claude remote-control` in `~/duet-work`
  - starts only if `~/.claude/.credentials.json` exists (`ConditionPathExists`); before the sign-in it is skipped, not failed
  - `PATH` is set to `/run/wrappers/bin`, your per-user profile and `/run/current-system/sw/bin`, so sessions have the normal tools
  - `Restart = always`, 15 s apart (the server exits after about 10 minutes without network)

### Hook it up

1. Sign in once by hand.
   Why: the service has no terminal to ask for the sign-in.
   ```sh
   cd ~/duet-work
   claude
   ```
   Sign in with the Claude account and trust the folder when asked, then quit Claude Code (`/exit`).
   Check:
   ```sh
   test -f ~/.claude/.credentials.json && echo signed-in
   ```
   Prints `signed-in`.

2. Start the service.
   ```sh
   systemctl --user restart claude-remote-control
   ```
   Check:
   ```sh
   systemctl --user is-active claude-remote-control
   ```
   Prints `active`.

3. From a Claude chat, start a session on this machine. How the chat lists the machine is up to Claude's side (not confirmed from the config).
   Check: `journalctl --user -u claude-remote-control -n 20 --no-pager` shows the new session.

### Use it

- Sessions work inside `~/duet-work`. Put repos or files there (or have the session clone them there).
- Check it is up before you rely on it from your phone:
  ```sh
  systemctl --user is-active claude-remote-control
  ```

### Start, stop, restart

User service: no `sudo`, no password.
```sh
systemctl --user restart claude-remote-control
```
```sh
systemctl --user stop claude-remote-control
```
```sh
systemctl --user start claude-remote-control
```
A `stop` lasts until the next boot (it is `wantedBy default.target`, with linger on).

### Health and logs

```sh
systemctl --user status claude-remote-control
```
```sh
systemctl --user is-active claude-remote-control
```
```sh
journalctl --user -u claude-remote-control -b --no-pager -n 50
```
```sh
loginctl show-user rileyt -p Linger
```
```sh
claude --version
```
```sh
ls -ld ~/duet-work
```
```sh
test -f ~/.claude/.credentials.json && echo signed-in
```
`Linger=yes` means it starts at boot. `nixctl logs` reads system units only, so use the `journalctl --user` line here.

### Turn it on or off for good

The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md); the `nixctl` commands are in [nixctl](nixctl.md).

The line is `my.agents.claude-remote.enable = true;` in `hosts/nixos/default.nix`.

1. Go to the repo on `staging`.
   ```sh
   cd /etc/nixos
   git switch staging
   git pull
   ```
2. Flip the line.
   ```sh
   nixctl disable agents/claude-remote
   ```
   (Back on: `nixctl enable agents/claude-remote`.)
3. Check the config.
   ```sh
   nixctl check
   ```
4. Commit and push.
   ```sh
   git commit -am "claude-remote: turn off"
   git push
   ```
   Why: `check.yml` builds on runner `nixos`, `promote` moves `main`, Comin switches within about 60 seconds.
   Check: `systemctl --user status claude-remote-control` says the unit is not found (or `active` when turning on).

### Change its settings

In `modules/agents/claude-remote.nix` (or the host file), then the `staging` commit and push flow.
- Different folder: set `my.agents.claude-remote.folder = "other-name";` in `hosts/nixos/default.nix`. Keep it the same as Minty's if both should match.
- Claude Code version: set by hand in `modules/system/overlays.nix` (`claude-code = unstable.claude-code.override { manifest = ...; }`): the version, and the linux-x64 `binary` and `checksum`. The steps are in the comment there. Updating `nixpkgs-unstable` does not move it while the override is there; delete the override when the pin catches up. The deploy restarts `claude-remote-control`, which ends the Claude Code sessions running through it, so merge when none is working.

### Troubleshooting

**Status says "condition failed" / skipped**
- Cause: no sign-in yet (`~/.claude/.credentials.json` missing).
- Check: `test -f ~/.claude/.credentials.json && echo signed-in` prints nothing.
- Fix: Hook it up, step 1, then `systemctl --user restart claude-remote-control`.

**It keeps restarting**
- Cause: no network (it exits after about 10 minutes without one), or the sign-in expired.
- Check:
  ```sh
  journalctl --user -u claude-remote-control -b --no-pager -n 50
  ```
- Fix: fix the network; if the log asks for a sign-in, run `claude` in `~/duet-work` again and restart the service.

**Not running after a reboot**
- Cause: linger is off.
- Check: `loginctl show-user rileyt -p Linger` prints `Linger=no`.
- Fix: the module sets it; check `nixctl status` that the running system is the latest.

**Sessions say a command is not found**
- Cause: the program is not on the unit's `PATH`.
- Fix: install it system-wide (`hosts/nixos/packages.nix`) or per user, then restart the service.

### Remove it

Turn it off as above. The service goes away (whether linger is switched off again is not confirmed from the config). `~/duet-work` and `~/.claude/` (including the sign-in) stay, so turning it back on needs no new sign-in.

## Minty

Minty has its own copy as a user unit, `~/.config/systemd/user/claude-remote-control.service`. It runs `claude remote-control` in `~/duet-work`, restarts always, and only starts if `~/.claude/.credentials.json` exists. Claude Code 2.1.325. No local port.

```sh
systemctl --user status claude-remote-control --no-pager
```

```sh
journalctl --user -u claude-remote-control -n 15 --no-pager
```

Both ran on Dec 6, 2026 (log line: "Capacity: 1/32 ... Minty"). Restart (not run):

```sh
systemctl --user restart claude-remote-control
```

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.

**Dec 24, 2026 (2.1.311 → 2.1.358):** the package built, and its built-in `claude --version` check passed (`2.1.358 (Claude Code)`). A diff against the running system showed only `claude-code: 2.1.311 → 2.1.358`. The `claude-remote-control` unit's start command points at the new package. Reading the version after the deploy: `claude --version`, and `systemctl --user show claude-remote-control -p ExecStart --value` (the store path names the version).
