#!/usr/bin/python3 -I
import json
import os
import stat
import sys

COMMON = sys.argv[1] if len(sys.argv) > 1 else "/games/steam/common"
MARKER = "files/steampipe_fixups_mtime"
DIR_FLAGS = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC


def walk(top_fd, parts, create=False):
    fd = os.dup(top_fd)
    try:
        for part in parts:
            if part in ("", ".", ".."):
                raise OSError(f"refusing path component {part!r}")
            if create:
                try:
                    os.mkdir(part, 0o2775, dir_fd=fd)
                except FileExistsError:
                    pass
            nxt = os.open(part, DIR_FLAGS, dir_fd=fd)
            os.close(fd)
            fd = nxt
        return fd
    except BaseException:
        os.close(fd)
        raise


def make_read_only(tool_fd, rel):
    *dirs, name = rel.split("/")
    dir_fd = walk(tool_fd, dirs)
    try:
        fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC, dir_fd=dir_fd)
    except OSError:
        return
    finally:
        os.close(dir_fd)
    try:
        st = os.fstat(fd)
        if stat.S_ISREG(st.st_mode):
            os.fchmod(fd, stat.S_IMODE(st.st_mode) & ~(stat.S_IWUSR | stat.S_IWGRP | stat.S_IWOTH))
    finally:
        os.close(fd)


def write_marker(tool_fd, value):
    *dirs, name = MARKER.split("/")
    dir_fd = walk(tool_fd, dirs)
    try:
        tmp = f".{name}.monarchy"
        try:
            os.unlink(tmp, dir_fd=dir_fd)
        except FileNotFoundError:
            pass
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC, 0o664, dir_fd=dir_fd)
        with os.fdopen(fd, "w") as f:
            os.fchmod(f.fileno(), 0o664)
            f.write(value + "\n")
        os.rename(tmp, name, src_dir_fd=dir_fd, dst_dir_fd=dir_fd)
    finally:
        os.close(dir_fd)


def read_marker(tool_fd):
    *dirs, name = MARKER.split("/")
    try:
        dir_fd = walk(tool_fd, dirs)
    except OSError:
        return None
    try:
        fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC, dir_fd=dir_fd)
    except OSError:
        return None
    finally:
        os.close(dir_fd)
    with os.fdopen(fd) as f:
        return f.readline().strip()


def restore(common_fd, tool):
    try:
        tool_fd = os.open(tool, DIR_FLAGS, dir_fd=common_fd)
    except NotADirectoryError:
        return False
    try:
        try:
            fd = os.open("steampipe_fixups.json", os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC, dir_fd=tool_fd)
        except FileNotFoundError:
            return False
        with os.fdopen(fd) as f:
            st = os.fstat(f.fileno())
            if not stat.S_ISREG(st.st_mode):
                return False
            fixups = json.load(f)
        wanted = str(st.st_mtime)
        if read_marker(tool_fd) == wanted:
            return False
        for rel in fixups.get("empty_dirs", []):
            os.close(walk(tool_fd, rel.split("/"), create=True))
        for rel in fixups.get("no_write_paths", []):
            make_read_only(tool_fd, rel)
        write_marker(tool_fd, wanted)
        return True
    finally:
        os.close(tool_fd)


def main():
    try:
        common_fd = os.open(COMMON, DIR_FLAGS)
    except FileNotFoundError:
        return 0
    status = 0
    try:
        for tool in sorted(os.listdir(common_fd)):
            try:
                if restore(common_fd, tool):
                    print(f"applied Proton's file fixups to {tool}")
            except Exception as e:
                print(f"{tool}: {e}", file=sys.stderr)
                status = 1
    finally:
        os.close(common_fd)
    return status


if __name__ == "__main__":
    sys.exit(main())
