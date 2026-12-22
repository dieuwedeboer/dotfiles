#!/usr/bin/env bash
# omarchy-boot-cmdline on a ZFSBootMenu host: the same set/unset/get of a
# named group of kernel parameters, kept in the pool's
# org.zfsbootmenu:commandline, which every boot environment inherits and
# ZFSBootMenu reads at each boot. systemd-boot reads it from the image, so on
# a box that boots with it (ADR 0020) the images are published again.
#
# Each group is recorded beside it in two user properties:
#   org.monarchy:cmdline-<name>        the parameters as given, for get
#   org.monarchy:cmdline-added-<name>  the ones that were not there already
# The command line is rebuilt on every change as its base, the parameters no
# group added, followed by every group's parameters. A parameter that was on
# the command line before any group stays on it whatever the groups do.
set -euo pipefail

ZFS=${MONARCHY_ZFS:-zfs}
LINE=org.zfsbootmenu:commandline
GROUP=org.monarchy:cmdline-
ADDED=org.monarchy:cmdline-added-

usage() {
    echo "Usage: omarchy-boot-cmdline set NAME PARAMS... | unset NAME | get NAME" >&2
    exit 2
}

# A caller that points the drop-in directories somewhere else is working out
# what would be set without touching it (migrations 1795354093 and 1796559010
# do, in scratch directories): the packaged script answers that in the
# directories it was given.
if [ "${OMARCHY_BOOT_LIMINE_DROPINS:-/etc/limine-entry-tool.d}" != /etc/limine-entry-tool.d ] \
    || [ "${OMARCHY_BOOT_CMDLINE_DIR:-/etc/cmdline.d}" != /etc/cmdline.d ]; then
    exec "${MONARCHY_SRC:-/usr/share/omarchy}/bin/omarchy-boot-cmdline" "$@"
fi

(($# >= 2)) || usage
action=$1 name=$2
shift 2
[[ $name =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || { echo "Invalid group name: $name" >&2; exit 2; }
# ZFS user property names are lower case.
key=${name,,}

pool() {
    local src
    [ "$(findmnt -n -o FSTYPE /)" = zfs ] || {
        echo "omarchy-boot-cmdline: / is not on ZFS; nothing here reads a kernel command line" >&2
        exit 1
    }
    src=$(findmnt -n -o SOURCE /)
    printf '%s\n' "${src%%/*}"
}

local_value() {
    local v
    v=$("$ZFS" get -H -o value -s local "$1" "$2" 2>/dev/null || true)
    [ "$v" = - ] && v=""
    printf '%s\n' "$v"
}

# "<kind> <group> <value>" for every group property set on the pool.
groups() {
    local prop value
    while IFS=$'\t' read -r prop value; do
        case $prop in
            "$ADDED"*) printf 'added %s %s\n' "${prop#"$ADDED"}" "$value" ;;
            "$GROUP"*) printf 'group %s %s\n' "${prop#"$GROUP"}" "$value" ;;
        esac
    done < <("$ZFS" get -H -o property,value -s local all "$1" 2>/dev/null || true)
}

# Writes the command line and the added records for the groups given as
# "<group> <params>" lines on stdin, and drops every other group's.
rebuild() {
    local p=$1 kind g value tok
    local -a line=() wanted=() old_groups=()
    local -A added_by_any=() in_line=() in_base=() keep=()
    while read -r kind g value; do
        [ "$kind" = added ] || { old_groups+=("$g"); continue; }
        # shellcheck disable=SC2086 # split into parameters
        for tok in $value; do added_by_any[$tok]=1; done
    done < <(groups "$p")

    # shellcheck disable=SC2086 # split into parameters
    for tok in $(local_value "$LINE" "$p"); do
        [ -n "${added_by_any[$tok]:-}" ] && continue
        [ -n "${in_line[$tok]:-}" ] || line+=("$tok")
        in_base[$tok]=1
        in_line[$tok]=1
    done

    while read -r g value; do
        [ -n "$g" ] || continue
        keep[$g]=1
        wanted=()
        # shellcheck disable=SC2086 # split into parameters
        for tok in $value; do
            [ -n "${in_base[$tok]:-}" ] && continue
            wanted+=("$tok")
            [ -n "${in_line[$tok]:-}" ] && continue
            line+=("$tok")
            in_line[$tok]=1
        done
        "$ZFS" set "$GROUP$g=$value" "$p"
        if ((${#wanted[@]})); then
            "$ZFS" set "$ADDED$g=${wanted[*]}" "$p"
        else
            "$ZFS" inherit "$ADDED$g" "$p"
        fi
    done
    "$ZFS" set "$LINE=${line[*]+"${line[*]}"}" "$p"
    for g in "${old_groups[@]+"${old_groups[@]}"}"; do
        [ -n "${keep[$g]:-}" ] && continue
        "$ZFS" inherit "$ADDED$g" "$p"
        "$ZFS" inherit "$GROUP$g" "$p"
    done
}

# Every group but this one, then this one with its new parameters if any.
groups_with() {
    local p=$1 params=$2 kind g value
    while read -r kind g value; do
        [ "$kind" = group ] && [ "$g" != "$key" ] && printf '%s %s\n' "$g" "$value"
    done < <(groups "$p")
    [ -z "$params" ] || printf '%s %s\n' "$key" "$params"
}

as_root() {
    if [ "$(id -u)" -ne 0 ]; then
        exec sudo "$0" "$action" "$name" "$@"
    fi
}

republish() {
    local image=${MONARCHY_BOOT_IMAGE:-/usr/local/lib/monarchy/boot-image}
    [ ! -x "$image" ] || "$image" sync
}

case $action in
set)
    (($#)) || usage
    params="$*"
    [[ $params != *'"'* && $params != *$'\n'* ]] || { echo "Parameters cannot contain quotes or newlines" >&2; exit 2; }
    as_root "$@"
    p=$(pool)
    rebuild "$p" < <(groups_with "$p" "$params")
    republish
    ;;
unset)
    (($# == 0)) || usage
    p=$(pool)
    [ -n "$(local_value "$GROUP$key" "$p")" ] || exit 0
    as_root
    rebuild "$p" < <(groups_with "$p" "")
    republish
    ;;
get)
    (($# == 0)) || usage
    p=$(pool)
    v=$(local_value "$GROUP$key" "$p")
    [ -z "$v" ] || printf '%s\n' "$v"
    ;;
*)
    usage
    ;;
esac
