#!/usr/bin/env bash
# An omarchy-zfs box gets the household's user layer and never the overlay
# (ADR 0018).
#
# Both halves are on the bar in CODING_STANDARDS.md. A fork box read as a
# Monarchy box gets the system layer: pacman hooks and a snapshot helper
# written for another pool, and an overlay over a tree the fork already
# patches. A box read as either when it is neither gets the same. And the
# first dotfile link on any box runs mise with --force, which deletes the
# box's own copies unless something set them aside first: irreversible.
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../helpers.sh
source "$TEST_DIR/../helpers.sh"
# shellcheck source=../../lib/monarchy.sh
source "$REPO/lib/monarchy.sh"
# shellcheck source=../../lib/packages.sh
source "$REPO/lib/packages.sh"
# shellcheck source=../../lib/household.sh
source "$REPO/lib/household.sh"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# ---- the kind of box -----------------------------------------------------

printf 'ID=cachyos\n' >"$tmp/os-cachyos"
printf 'ID=omarchy\nID_LIKE=arch\n' >"$tmp/os-omarchy"
printf '[options]\n[cachyos]\n[omarchy]\n[core]\n' >"$tmp/pacman-monarchy"
printf '[options]\n[omarchy-zfs]\n[omarchy]\n[core]\n[archzfs]\n' >"$tmp/pacman-fork"
printf '[options]\n[omarchy]\n[core]\n' >"$tmp/pacman-plain"

kind() {
    MONARCHY_ROOT_FSTYPE=$1 MONARCHY_OS_RELEASE="$tmp/$2" MONARCHY_PACMAN_CONF="$tmp/$3" \
        monarchy_box_kind
}

[ "$(kind zfs os-cachyos pacman-monarchy)" = monarchy ] \
    || fail "CachyOS on ZFS is not read as a Monarchy box"
[ "$(kind zfs os-omarchy pacman-fork)" = omarchy-zfs ] \
    || fail "a box with [omarchy-zfs] is not read as an omarchy-zfs box"
# A fork box that has taken the CachyOS kernels still carries [omarchy-zfs],
# and still must not get the overlay.
printf '[options]\n[omarchy-zfs]\n[omarchy]\n[core]\n[cachyos]\n' >"$tmp/pacman-fork-cachy"
[ "$(kind zfs os-omarchy pacman-fork-cachy)" = omarchy-zfs ] \
    || fail "an omarchy-zfs box with [cachyos] added is not read as omarchy-zfs"
[ "$(kind zfs os-omarchy pacman-plain)" = unknown ] \
    || fail "stock Omarchy on ZFS is not refused"
[ "$(kind btrfs os-cachyos pacman-monarchy)" = unknown ] \
    || fail "CachyOS on btrfs is not refused"
[ "$(kind btrfs os-omarchy pacman-fork)" = unknown ] \
    || fail "[omarchy-zfs] off a ZFS root is not refused"

# household_refresh refuses an unknown box before it writes anything.
out=$(MONARCHY_BOX=unknown household_refresh 2>&1) && rc=0 || rc=$?
[ "$rc" -ne 0 ] || fail "household_refresh ran on a box that is neither kind"
case "$out" in
    *"nothing applied"*) ;;
    *) fail "household_refresh stopped on an unknown box, but not at the refusal: $out" ;;
esac

# ---- the first dotfile link ------------------------------------------------

root="$tmp/repo/home"
home="$tmp/home"
mkdir -p "$root/.config/hypr" "$root/.config/foot" "$home/.config/hypr" "$home/.config/foot"
printf 'repo bindings\n' >"$root/.config/hypr/bindings.lua"
printf 'same\n' >"$root/.config/foot/foot.ini"
printf 'repo only\n' >"$root/.config/starship.toml"
printf 'box bindings, edited on this box\n' >"$home/.config/hypr/bindings.lua"
printf 'same\n' >"$home/.config/foot/foot.ini"
printf 'not in the repo\n' >"$home/.config/hypr/hyprland.lua"

backup="$tmp/backup"
HOME="$home" household_dotfiles_set_aside "$root" "$backup" >/dev/null

[ "$(cat "$backup/.config/hypr/bindings.lua")" = "box bindings, edited on this box" ] \
    || fail "the box's own bindings.lua was not kept in the backup"
[ ! -e "$home/.config/hypr/bindings.lua" ] \
    || fail "the box's bindings.lua is still in place for --force to delete"
[ "$(cat "$home/.config/foot/foot.ini")" = same ] \
    || fail "a file identical to the repo's was moved"
[ "$(cat "$home/.config/hypr/hyprland.lua")" = "not in the repo" ] \
    || fail "a file the repo does not link was moved"
[ "$(cd "$backup" && find . -type f | sort)" = "./.config/hypr/bindings.lua" ] \
    || fail "the backup holds more than the one differing file"
[ "$(cat "$root/.config/hypr/bindings.lua")" = "repo bindings" ] \
    || fail "the first link changed the checkout"

echo "omarchy-zfs box tests passed"
