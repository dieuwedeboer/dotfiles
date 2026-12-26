#!/usr/bin/python3 -I
# Installed to /usr/local/lib/monarchy/steam-libraries by lib/games.sh and run
# as each player by the monarchy-steam-libraries user unit at login, before
# anything starts Steam.
#
# Adds this player's library on each drive in /etc/monarchy/steam-drives to
# their Steam (ADR 0021). Steam keeps the list in two copies of
# libraryfolders.vdf, reads it at start and writes it back while running, so
# it is left alone while this player's Steam runs, and until Steam has made
# the file itself. A library is added once: a player who removes it in Steam
# does not get it back at the next login.

import os
import pwd
import re
import secrets
import subprocess
import sys

DRIVES = "/etc/monarchy/steam-drives"
STATE = "monarchy/steam-libraries"


def steam_running():
    return subprocess.run(["pgrep", "-u", str(os.getuid()), "-x", "steam"], capture_output=True).returncode == 0


def drives():
    try:
        with open(DRIVES) as f:
            lines = [line.strip().rstrip("/") for line in f]
    except FileNotFoundError:
        return []
    return [line for line in lines if re.fullmatch(r"/\S+", line)]


def write(path, text):
    tmp = f"{path}.monarchy"
    with open(tmp, "w") as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    if os.path.exists(path):
        os.chmod(tmp, os.stat(path).st_mode & 0o777)
    os.replace(tmp, path)


def content_id(library, label):
    path = os.path.join(library, "libraryfolder.vdf")
    try:
        with open(path) as f:
            found = re.search(r'"contentid"\s+"(\d+)"', f.read())
        if found:
            return found[1]
    except FileNotFoundError:
        pass
    new = str(secrets.randbits(63))
    write(path, f'"libraryfolder"\n{{\n\t"contentid"\t\t"{new}"\n\t"label"\t\t"{label}"\n}}\n')
    return new


def add(text, library, label, content):
    end = text.rstrip()
    if not end.startswith('"libraryfolders"') or not end.endswith("}"):
        raise ValueError("not a library list")
    number = max([int(n) for n in re.findall(r'^\t"(\d+)"\s*$', text, re.M)], default=-1) + 1
    entry = (
        f'\t"{number}"\n\t{{\n'
        f'\t\t"path"\t\t"{library}"\n'
        f'\t\t"label"\t\t"{label}"\n'
        f'\t\t"contentid"\t\t"{content}"\n'
        "\t\t\"apps\"\n\t\t{\n\t\t}\n\t}\n"
    )
    return end[:-1] + entry + "}\n"


def main():
    me = pwd.getpwuid(os.getuid())
    steam = os.path.join(me.pw_dir, ".local/share/Steam")
    lists = [os.path.join(steam, d, "libraryfolders.vdf") for d in ("steamapps", "config")]
    lists = [p for p in lists if os.path.isfile(p)]
    if not lists or steam_running():
        return 0
    state = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.join(me.pw_dir, ".local/state"), STATE)
    try:
        with open(state) as f:
            done = set(f.read().splitlines())
    except FileNotFoundError:
        done = set()
    for drive in drives():
        library = f"{drive}/steam/players/{me.pw_name}"
        if library in done or not os.path.ismount(f"{library}/steamapps/common"):
            continue
        label = os.path.basename(drive)
        content = content_id(library, label)
        for path in lists:
            with open(path) as f:
                text = f.read()
            if f'"{library}"' not in text:
                write(path, add(text, library, label, content))
                print(f"added {library} to {path}")
        done.add(library)
        os.makedirs(os.path.dirname(state), exist_ok=True)
        write(state, "".join(f"{line}\n" for line in sorted(done)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
