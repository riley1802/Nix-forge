"""Reads what the agent wrote, without being led elsewhere.

The night agent owns its work folder, so anything in it may be a symlink to a
file it cannot see itself, such as a key. Every step below ROOT is opened
without following links.

  saferead.py read ROOT FILE     print a regular file (first 100 kB)
  saferead.py list ROOT FOLDER   print the names of its regular files
  saferead.py write ROOT FILE    replace it with stdin, as a new plain file
  saferead.py remove ROOT FILE   delete that entry (a link, not its target)
"""

import os
import pathlib
import stat
import sys

LIMIT = 100_000
FOLDER = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW


def open_below(root, parts, flags):
    """Opens root/parts..., refusing a symlink at root or anywhere below it."""
    here = os.open(root, FOLDER)
    try:
        for number, part in enumerate(parts, 1):
            if part in ("..", "/"):
                raise OSError(f"not below {root}: {part}")
            step = flags if number == len(parts) else FOLDER
            below = os.open(part, step, dir_fd=here)
            os.close(here)
            here = below
        return here
    except BaseException:
        os.close(here)
        raise


def read(root, relative, limit=LIMIT):
    # O_NONBLOCK: a pipe in the file's place must not hang the night.
    flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
    found = open_below(root, pathlib.PurePosixPath(relative).parts, flags)
    try:
        if not stat.S_ISREG(os.fstat(found).st_mode):
            raise OSError(f"not a plain file: {relative}")
        data = b""
        while len(data) < limit and (more := os.read(found, limit - len(data))):
            data += more
        return data.replace(b"\0", b"").decode(errors="replace")
    finally:
        os.close(found)


def names(root, relative):
    folder = open_below(root, pathlib.PurePosixPath(relative).parts, FOLDER)
    try:
        return sorted(
            name
            for name in os.listdir(folder)
            if stat.S_ISREG(os.stat(name, dir_fd=folder, follow_symlinks=False).st_mode)
        )
    finally:
        os.close(folder)


def remove(root, relative):
    path = pathlib.PurePosixPath(relative)
    folder = open_below(root, path.parts[:-1], FOLDER)
    try:
        os.unlink(path.name, dir_fd=folder)
    except FileNotFoundError:
        pass
    finally:
        os.close(folder)


def write(root, relative, text):
    remove(root, relative)
    path = pathlib.PurePosixPath(relative)
    folder = open_below(root, path.parts[:-1], FOLDER)
    try:
        # O_EXCL: a link put back in the meantime makes this fail.
        flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW
        with os.fdopen(os.open(path.name, flags, 0o664, dir_fd=folder), "w") as new:
            new.write(text)
    finally:
        os.close(folder)


if __name__ == "__main__":
    command, root, relative = sys.argv[1:4]
    try:
        if command == "read":
            sys.stdout.write(read(root, relative))
        elif command == "write":
            write(root, relative, sys.stdin.read())
        elif command == "remove":
            remove(root, relative)
        else:
            print("".join(f"{name}\n" for name in names(root, relative)), end="")
    except OSError:
        sys.exit(1)
