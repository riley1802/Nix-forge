# SSH

**Devices:** NixOS desktop (`nixos`), Minty, Raspberry Pi · **Module:** `modules/network/openssh.nix` (desktop) · **Last checked:** 2026-12-06

SSH gives a terminal on one machine from another. The desktop runs an SSH server that only answers on the tailnet, only for `rileyt`, and only with a key (no passwords). The desktop also has a shortcut, `ssh laptop`, to reach Minty.

## At a glance
| | |
|---|---|
| Address | `ssh rileyt@nixos` or `ssh rileyt@nixos.taile9f484.ts.net` (tailnet only) |
| Local port | 22 (accepted on `tailscale0` only) |
| Unit | `sshd.service` |
| Config | `modules/network/openssh.nix` |
| Data | `/home/rileyt/.ssh/` (keys, `authorized_keys`; local, not in git) |
| Secrets | private keys under `/home/rileyt/.ssh/` (never in the repo) |

## Desktop

### How it's set up

Sources: `modules/network/openssh.nix`, README "OpenSSH" and "System configuration".

- `services.openssh.enable = true` with:
  - `openFirewall = false` (its NixOS default would open 22 on every interface)
  - `AllowUsers = [ "rileyt" ]`
  - `PasswordAuthentication = false`, `KbdInteractiveAuthentication = false`
  - `PermitRootLogin = "no"`
- Firewall: TCP 22 open on `tailscale0` only. Not on the home network, the VPN or the internet.
- Allowed keys: the laptop's key `riley@rileys-minty` (ed25519) is declared in the module, and sshd also reads `/home/rileyt/.ssh/authorized_keys`.
- Client shortcut in the system SSH config:
  ```text
  Host laptop
    HostName rileys-minty.taile9f484.ts.net
    User riley
  ```
  The laptop account is `riley`, a different name from `rileyt` on the desktop (README).
- The README says the desktop's own key is `/home/rileyt/.ssh/id_ed25519.pub`, and it must be in `/home/riley/.ssh/authorized_keys` on the laptop for `ssh laptop` to work.

### Hook it up

1. Make sure the device you connect from is on the tailnet.
   Why: port 22 only answers on `tailscale0`.
   ```sh
   tailscale status
   ```
   Check: both machines are listed and not `offline`.

2. Add a new device's key (for a device other than Minty).
   Why: there are no passwords; only listed keys get in.
   On the desktop, add the device's public key (one line starting with `ssh-ed25519`) to `/home/rileyt/.ssh/authorized_keys`, or, to keep it in git, to `users.users.${config.my.user}.openssh.authorizedKeys.keys` in `modules/network/openssh.nix` and deploy.
   Check: from that device, `ssh rileyt@nixos` logs in without asking for a password.

### Use it

1. From the desktop to the laptop:
   ```sh
   ssh laptop
   ```
   Check: you get a `riley@rileys-minty` prompt. `exit` to leave.
2. See what `ssh laptop` will do without connecting:
   ```sh
   ssh -G laptop | grep -E '^(hostname|user) '
   ```
   Check: `hostname rileys-minty.taile9f484.ts.net` and `user riley`.
3. From the laptop (or any tailnet device with a listed key) to the desktop:
   ```sh
   ssh rileyt@nixos
   ```
4. Copy a file to the laptop:
   ```sh
   scp somefile laptop:~/
   ```

### Start, stop, restart

These ask for your password. Do not stop sshd while you are connected through it.
```sh
sudo systemctl restart sshd
```
```sh
sudo systemctl stop sshd
```
```sh
sudo systemctl start sshd
```
Check:
```sh
systemctl is-active sshd
```

### Health and logs

```sh
systemctl status sshd
```
```sh
systemctl is-active sshd
```
```sh
ss -ltn | grep ':22 '
```
```sh
ssh -G laptop | grep -E '^(hostname|user) '
```
```sh
tailscale status
```
```sh
journalctl -u sshd -b --no-pager -n 50
```
```sh
nixctl logs sshd
```
Failed logins show in the journal as `Connection closed by authenticating user` or `Invalid user` lines.

### Turn it on or off for good

The full deploy flow is in [GitOps and deploys](gitops-and-deploys.md); the `nixctl` commands are in [nixctl](nixctl.md).

The line is `my.network.openssh.enable = true;` in `hosts/nixos/default.nix`. Turning it off also removes the `ssh laptop` shortcut (it is in the same module).

1. Go to the repo on `staging`.
   ```sh
   cd /etc/nixos
   git switch staging
   git pull
   ```
2. Flip the line.
   ```sh
   nixctl disable network/openssh
   ```
   (Back on: `nixctl enable network/openssh`.)
3. Check the config.
   ```sh
   nixctl check
   ```
4. Commit and push.
   ```sh
   git commit -am "openssh: turn off"
   git push
   ```
   Why: `check.yml` builds on runner `nixos`, `promote` moves `main`, Comin switches within about 60 seconds.
   Check: `systemctl is-active sshd`.

### Change its settings

In `modules/network/openssh.nix`, then the `staging` commit and push flow.
- Another allowed account: add it to `AllowUsers`.
- Another key in git: add it to `openssh.authorizedKeys.keys`.
- Another shortcut: add a `Host` block to `programs.ssh.extraConfig`.
- Keep `openFirewall = false` and password login off.

### Troubleshooting

**`ssh rileyt@nixos` times out**
- Cause: the device is not on the tailnet, or sshd is down.
- Check (on the desktop):
  ```sh
  systemctl is-active sshd
  ```
  ```sh
  tailscale status
  ```
- Fix: connect the device to Tailscale; `sudo systemctl restart sshd`. From the home network without Tailscale it will never connect, by design.

**`Permission denied (publickey)`**
- Cause: the connecting device's key is not listed, or you used the wrong account name.
- Check: `journalctl -u sshd -b --no-pager -n 50` on the desktop.
- Fix: add its public key (Hook it up, step 2). Use `rileyt` for the desktop and `riley` for the laptop.

**`ssh laptop` fails**
- Cause: Minty is offline, its SSH server is not running, or the desktop's key is not in Minty's `/home/riley/.ssh/authorized_keys`.
- Check: `tailscale status` (is `rileys-minty` online?), `ssh -v laptop` for details.
- Fix: see the Minty section.

**`nixos` does not resolve**
- Use `nixos.taile9f484.ts.net`, and see [dnsproxy](dnsproxy.md).

### Remove it

Turn it off as above. `/home/rileyt/.ssh/` (keys and `authorized_keys`) stays on disk, so turning it back on restores access exactly as before.

## Minty

Minty runs OpenSSH 9.6p1 server (`ssh.service`, Ubuntu package `openssh-server`). It listens on port 22 on **every** address (`0.0.0.0:22`, `[::]:22`), not just the tailnet. Account `riley`, home `/home/riley`. Keys in `~/.ssh/`: `id_ed25519` and `nix-forge-recovery`; there is no `~/.ssh/config`.

From Minty, the Pi works by its home-network address with a key:

```sh
ssh rileyt@192.168.50.112
```

The Pi's tailnet address (`100.96.188.54`) and the name `raspberrypi` fail from Minty with "Host key verification failed", because Minty has only saved the Pi's key under `192.168.50.112`. The desktop can't reach the Pi over SSH at all yet: it has no saved host key for it, and `raspberrypi` doesn't resolve there. Setting that up is a separate job.

Checks on Minty (ran read-only on Dec 6, 2026):

```sh
systemctl status ssh --no-pager
```

```sh
ss -tlnp | grep ':22 '
```

## Raspberry Pi

The Pi (`raspberrypi`, Debian 13) runs `ssh.service` on port 22, active and enabled. Account `rileyt`. Its host key is ed25519 with fingerprint `SHA256:1bjc0wiUmaOLo14c6xD26B5stZOPQXJuaPwnWKkNj5M`. Compare that number the first time you connect from a new machine; if it ever differs, stop.

```sh
ssh rileyt@192.168.50.112
```

Check on the Pi (ran read-only on Dec 6, 2026):

```sh
systemctl status ssh --no-pager
```

## Tested
Not test-run. Riley asked on Dec 6, 2026 to skip running each command, so the commands above come from the config and haven't been run on the desktop yet. The read-only ones (status, logs, health checks) are safe to try first.
