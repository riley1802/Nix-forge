#!/usr/bin/env python3
"""Tells the desktop while Rust is open on this computer.

The desktop runs its Rust server only while this says so, and stops it 2
minutes after the last word (modules/gaming/rust-server.nix). While Rust is
open, one SSH connection sends a line every 15 seconds. Nothing connects
while it is closed.
Guide: docs/guides/rust-server.md
"""
import argparse
import os
import signal
import subprocess
import sys
import time

RUST = "252490"  # Rust's Steam app ID
GAME = "RustClient.exe"
LOOK = 2  # seconds between looks at the process list
TELL = 15  # seconds between lines to the desktop
RETRY = 5  # seconds before a new SSH connection after one drops


def read(path):
    with open(path, "rb") as f:
        return f.read()


def is_open(app=RUST, proc="/proc"):
    """True from the moment Steam launches the game until it has gone.

    Steam wraps every game in `reaper SteamLaunch AppId=N -- ...`, which is
    there before the game itself, and leaves only after it. The game's own
    name is the second sign, for a start that didn't go through Steam.
    """
    for pid in os.listdir(proc):
        if not pid.isdigit():
            continue
        try:
            name = read(f"{proc}/{pid}/comm").strip().decode(errors="replace")
            if name != "reaper" and not (name == GAME and app == RUST):
                continue
            args = read(f"{proc}/{pid}/cmdline").split(b"\0")
        except OSError:
            continue  # it ended while we looked
        if name == GAME and args != [b""]:  # empty: dead, waiting to be cleared
            return True
        if args[1:3] == [b"SteamLaunch", f"AppId={app}".encode()]:
            return True
    return False


class Line:
    """The SSH connection to the desktop. Opens again by itself if it drops."""

    def __init__(self, command):
        self.command = command
        self.ssh = None
        self.last_try = None

    def tell(self, now):
        """Sends one line. True if SSH took it."""
        if self.ssh and self.ssh.poll() is not None:
            print(f"connection to the desktop ended (exit {self.ssh.returncode})", flush=True)
            self.drop()
        if not self.ssh:
            if self.last_try is not None and now - self.last_try < RETRY:
                return False
            self.last_try = now
            self.ssh = subprocess.Popen(self.command, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)
        try:
            self.ssh.stdin.write(b"open\n")
            self.ssh.stdin.flush()
        except OSError:
            self.drop()
            return False
        return True

    def drop(self):
        ssh, self.ssh = self.ssh, None
        if not ssh:
            return
        try:
            ssh.stdin.close()
        except OSError:
            pass
        try:
            ssh.wait(5)
        except subprocess.TimeoutExpired:
            ssh.kill()
            ssh.wait()


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--app", default=RUST, help="Steam app ID to watch")
    p.add_argument("--host", default="rileyt@nixos.taile9f484.ts.net")
    p.add_argument("--command", default="rust-server-minty-open", help="what to run on the desktop")
    p.add_argument("--ssh", default="ssh")
    a = p.parse_args()
    # ServerAlive: notice a dead network within 30 seconds and connect again.
    line = Line([a.ssh, "-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=5",
                 "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=2", a.host, a.command])
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    was, told = False, None
    try:
        while True:
            now = time.monotonic()
            opened = is_open(a.app)
            if opened != was:
                print("the game is open" if opened else "the game is closed", flush=True)
                was, told = opened, None
                if not opened:
                    line.drop()
            # A dropped connection is retried soon, not at the next line.
            dead = line.ssh is None or line.ssh.poll() is not None
            if opened and (told is None or dead or now - told >= TELL):
                if line.tell(now):
                    told = now
            time.sleep(LOOK)
    finally:
        line.drop()


if __name__ == "__main__":
    main()
