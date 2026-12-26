#!/usr/bin/python3 -I
# Installed to /usr/local/lib/monarchy/steam-groupwrite by lib/games.sh and
# run as root by the monarchy-steam-groupwrite timer every two minutes, and on
# every apply.
#
# Gives group write back to every file and directory in the shared Steam
# library that lacks it. Steam creates files with explicit modes (644, 755,
# and 700 for a runtime's var), which override the default ACL, so nothing it
# writes is group-writable. The next player's Steam to update those files
# opens them for writing and gets "Access Denied"; on 12 December 2026 that
# stopped an update of Steam Linux Runtime 4 part way and no Proton game
# launched for anyone. Owners stay as they are: no Steam update in any
# player's logs has failed on a chmod or a time change (ADR 0016).
#
# Every player can write anywhere in the library, so this never follows a
# symlink and changes a mode only through a descriptor opened with
# O_NOFOLLOW, after checking it is the file it examined.

import os
import stat
import sys

COMMONS = sys.argv[1:] or ["/games/steam/common"]
OPEN_FLAGS = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC | os.O_NOCTTY


def wanted_mode(st):
    mode = stat.S_IMODE(st.st_mode)
    if stat.S_ISDIR(st.st_mode):
        return mode | 0o2070
    want = mode | 0o060
    if mode & 0o100:
        want |= 0o010
    return want


def fix(dir_fd, name, dev):
    st = os.stat(name, dir_fd=dir_fd, follow_symlinks=False)
    if st.st_dev != dev or not (stat.S_ISREG(st.st_mode) or stat.S_ISDIR(st.st_mode)):
        return 0
    mode = wanted_mode(st)
    if stat.S_IMODE(st.st_mode) == mode:
        return 0
    fd = os.open(name, OPEN_FLAGS, dir_fd=dir_fd)
    try:
        now = os.fstat(fd)
        if (now.st_dev, now.st_ino) != (st.st_dev, st.st_ino):
            return 0
        os.fchmod(fd, mode)
    finally:
        os.close(fd)
    return 1


def share(common):
    try:
        top = os.open(common, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC)
    except FileNotFoundError:
        return 0
    dev = os.fstat(top).st_dev
    changed = errors = 0
    try:
        for _, dirs, files, dir_fd in os.fwalk(dir_fd=top, follow_symlinks=False):
            for name in dirs + files:
                try:
                    changed += fix(dir_fd, name, dev)
                except FileNotFoundError:
                    pass
                except OSError as e:
                    errors += 1
                    if errors <= 5:
                        print(f"{name}: {e.strerror}", file=sys.stderr)
    finally:
        os.close(top)
    if changed:
        print(f"gave group write to {changed} path(s) in {common}")
    return 1 if errors else 0


def main():
    return max([share(common) for common in COMMONS])


if __name__ == "__main__":
    sys.exit(main())
