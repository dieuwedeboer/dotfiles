#!/usr/bin/python3 -I
# Installed to /usr/local/lib/monarchy/steam-window by lib/games.sh and run as
# each player by the monarchy-steam-window user unit at login, before
# anything starts Steam.
#
# Sets the player's Steam to update games in the background only within that
# player's own hours, from /etc/monarchy/steam-update-windows, so no two
# players' Steam update the shared library at the same time (ADR 0016). It is
# Steam's own "Only auto-update games between" setting, in config.vdf. Steam
# reads that file at start and writes it back on exit, so it is left alone
# while this player's Steam runs.

import os
import pwd
import subprocess
import sys

WINDOWS = "/etc/monarchy/steam-update-windows"
BLOCK = ["installconfigstore", "software", "valve", "steam"]


def my_window(user):
    try:
        with open(WINDOWS) as f:
            for line in f:
                parts = line.split()
                if len(parts) == 3 and parts[0] == user and parts[1].isdigit() and parts[2].isdigit():
                    return parts[1], parts[2]
    except FileNotFoundError:
        pass
    return None


def steam_running(user):
    return subprocess.run(["pgrep", "-u", user, "-x", "steam"], capture_output=True).returncode == 0


def unquote(s):
    return s[1:-1] if len(s) >= 2 and s[0] == '"' and s[-1] == '"' else s


def apply(lines, want):
    stack, pending, opened_at, seen = [], None, None, set()
    out = []
    for line in lines:
        s = line.strip()
        if s == "{":
            stack.append((pending or "").lower())
            pending = None
            out.append(line)
            if stack == BLOCK:
                opened_at = len(out)
            continue
        if s == "}":
            if stack == BLOCK:
                missing = [k for k in want if k not in seen]
                if opened_at is not None and missing:
                    pad = "\t" * len(stack)
                    out[opened_at:opened_at] = [f'{pad}"{k}"\t\t"{want[k]}"\n' for k in missing]
                    seen.update(missing)
            if stack:
                stack.pop()
            out.append(line)
            continue
        parts = s.split("\t")
        parts = [p for p in parts if p]
        if len(parts) == 1:
            pending = unquote(parts[0])
        elif len(parts) == 2 and stack == BLOCK and unquote(parts[0]) in want:
            key = unquote(parts[0])
            seen.add(key)
            line = line[: len(line) - len(line.lstrip())] + f'"{key}"\t\t"{want[key]}"\n'
        out.append(line)
    return out if seen >= set(want) else None


def main():
    user = pwd.getpwuid(os.getuid()).pw_name
    window = my_window(user)
    if window is None:
        return 0
    vdf = os.path.expanduser("~/.local/share/Steam/config/config.vdf")
    if not os.path.isfile(vdf) or steam_running(user):
        return 0
    want = {
        "AutoUpdateWindowEnabled": "1",
        "AutoUpdateWindowStart": window[0],
        "AutoUpdateWindowEnd": window[1],
    }
    with open(vdf) as f:
        lines = f.readlines()
    new = apply(lines, want)
    if new is None:
        print(f"{vdf}: no Steam settings block found", file=sys.stderr)
        return 1
    if new == lines:
        return 0
    tmp = f"{vdf}.monarchy"
    with open(tmp, "w") as f:
        f.writelines(new)
    os.chmod(tmp, os.stat(vdf).st_mode & 0o7777)
    os.replace(tmp, vdf)
    print(f"Steam updates games in the background between {window[0]}:00 and {window[1]}:00")
    return 0


if __name__ == "__main__":
    sys.exit(main())
