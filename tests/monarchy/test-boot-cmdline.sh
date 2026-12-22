#!/usr/bin/env bash
# The omarchy-boot-cmdline wrap against a fake pool. The command line it
# edits is the one every boot environment boots with: a group must never take
# away a parameter it did not add.
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../helpers.sh
source "$TEST_DIR/../helpers.sh"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
store="$tmp/props"
mkdir -p "$store" "$tmp/bin"

cat >"$tmp/bin/zfs" <<EOF
#!/usr/bin/env bash
store="$store"
EOF
cat >>"$tmp/bin/zfs" <<'EOF'
case "$1" in
    get)
        prop=${*: -2:1}
        if [ "$prop" = all ]; then
            for f in "$store"/*; do
                [ -f "$f" ] && printf '%s\t%s\n' "$(basename "$f")" "$(cat "$f")"
            done
        elif [ -f "$store/$prop" ]; then
            cat "$store/$prop"
        else
            echo -
        fi
        ;;
    set) printf '%s\n' "${2#*=}" >"$store/${2%%=*}" ;;
    inherit) rm -f "$store/$2" ;;
    *) exit 1 ;;
esac
EOF
cat >"$tmp/bin/findmnt" <<'EOF'
#!/bin/sh
case "$*" in
    *FSTYPE*) echo zfs ;;
    *SOURCE*) echo tank/ROOT/cos ;;
esac
EOF
printf '#!/bin/sh\necho 0\n' >"$tmp/bin/id"
chmod +x "$tmp/bin/"*

run() { MONARCHY_BOOT_IMAGE="$tmp/none" PATH="$tmp/bin:$PATH" bash "$LIB/stubs/wrap-boot-cmdline.sh" "$@"; }
line() { cat "$store/org.zfsbootmenu:commandline"; }

base="rw quiet splash loglevel=0 initramfs_async=0"
printf '%s\n' "$base" >"$store/org.zfsbootmenu:commandline"

run set amd-gpu-memory ttm.pages_limit=100 quiet
[ "$(line)" = "$base ttm.pages_limit=100" ] || fail "set: '$(line)'"
[ "$(run get amd-gpu-memory)" = "ttm.pages_limit=100 quiet" ] || fail "get: '$(run get amd-gpu-memory)'"

run set fred ttm.pages_limit=100 fred=on
[ "$(line)" = "$base ttm.pages_limit=100 fred=on" ] || fail "second group: '$(line)'"

# A parameter two groups ask for stays until neither does, and one that was
# there before any group never goes.
run unset amd-gpu-memory
[ "$(line)" = "$base ttm.pages_limit=100 fred=on" ] || fail "unset kept the wrong set: '$(line)'"
[ -z "$(run get amd-gpu-memory)" ] || fail "get after unset is not empty"

run set fred fred=off
[ "$(line)" = "$base fred=off" ] || fail "reset of a group: '$(line)'"

run unset fred
[ "$(line)" = "$base" ] || fail "unset of every group did not leave the base: '$(line)'"
[ -z "$(find "$store" -name 'org.monarchy:*')" ] || fail "group records left behind"

# Upper case group names map onto ZFS's lower case property names.
run set Zenbook-A16 i915.x=1
[ "$(run get Zenbook-A16)" = i915.x=1 ] || fail "mixed-case group not found by get"
run unset Zenbook-A16
[ "$(line)" = "$base" ] || fail "mixed-case unset: '$(line)'"

run unset never-set
[ "$(line)" = "$base" ] || fail "unset of an unknown group changed the line"

if run set bad 'a="b"' 2>/dev/null; then fail "quotes were accepted"; fi
[ "$(line)" = "$base" ] || fail "a refused set changed the line"

# A dry run into scratch directories goes to the packaged script and leaves
# the pool alone.
mkdir -p "$tmp/src/bin"
printf '#!/bin/sh\necho "packaged $*"\n' >"$tmp/src/bin/omarchy-boot-cmdline"
chmod +x "$tmp/src/bin/omarchy-boot-cmdline"
got=$(MONARCHY_SRC="$tmp/src" OMARCHY_BOOT_LIMINE_DROPINS="$tmp/scratch" run set amd-gpu-memory x=1)
[ "$got" = "packaged set amd-gpu-memory x=1" ] || fail "dry run not passed through: '$got'"
[ "$(line)" = "$base" ] || fail "a dry run changed the pool"
got=$(MONARCHY_SRC="$tmp/src" OMARCHY_BOOT_LIMINE_DROPINS=/etc/limine-entry-tool.d run set amd-gpu-memory x=1)
[ -z "$got" ] && [ "$(line)" = "$base x=1" ] || fail "the default drop-in directory was taken for a dry run"

echo "boot-cmdline: passed"
