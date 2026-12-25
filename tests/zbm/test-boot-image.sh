#!/usr/bin/env bash
# What reaches the unencrypted ESP: never a pool key, never an image that
# cannot import the pool, and never at the cost of the last one that boots.
set -euo pipefail
shopt -s nullglob

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../helpers.sh
source "$TEST_DIR/../helpers.sh"
# shellcheck source=../../lib/boot-image.sh
source "$REPO/lib/boot-image.sh"

tmp=$(mktemp -d)
trap 'rm -rf "${tmp:?}"' EXIT
export BI_TMP=$tmp/work BI_LOCK=$tmp/lock BI_LOADER=$tmp/systemd-bootx64.efi
export BI_ZFS_ETC=$tmp/etc-zfs BI_ZBM_YAML=$tmp/zbm.yaml
mkdir -p "$BI_TMP" "$BI_ZFS_ETC"
echo loader >"$BI_LOADER"
key=$BI_ZFS_ETC/zroot.key
printf 'correct horse' >"$key"

# box <name>: a machine with nothing published yet.
box() {
    B=$tmp/$1
    export BI_MARKER=$B/marker BI_POST_HOOK=$B/post-hook BI_ESP=$B/esp BI_BOOT=$B/boot BI_MODULES=$B/modules
    mkdir -p "$BI_ESP/EFI/zbm" "$BI_BOOT" "$BI_MODULES"
    local v
    for v in 3.0.1_1 3.1.0_1; do
        echo "$v" >"$BI_ESP/EFI/zbm/vmlinuz-linux-cachyos-$v"
        echo "$v" >"$BI_ESP/EFI/zbm/initramfs-$v.img"
    done
}

free=$((900 * 1048576))
live=pool/ROOT/root
bi_owned() { [ -e "$1" ]; }
bi_unpack() { cp -a "$(head -n1 "$1")/." "$2"; }
bi_ukify() {
    local a out=""
    for a in "$@"; do case $a in --output=*) out=${a#--output=} ;; esac; done
    printf '%s\n' "$@" >"$out"
}
bi_esp_mounted() { true; }
bi_esp_free() { echo "$free"; }
bi_root() { echo pool/ROOT/root; }
bi_bootfs() { echo "$live"; }
bi_zfs() {
    case $1 in
        encryptionroot) echo pool ;;
        keylocation) echo "file://$key" ;;
        org.zfsbootmenu:commandline) echo "rw quiet" ;;
    esac
}

# kernel <pkgbase> <kver> [nozfs]: installs a kernel and builds its image.
kernel() {
    tree=$B/tree-$1-$2
    mkdir -p "$BI_MODULES/$2" "$tree/etc/zfs" "$tree/hooks" "$tree/usr/lib/modules/$2"
    echo "$1" >"$BI_MODULES/$2/pkgbase"
    echo "kernel $2" >"$BI_MODULES/$2/vmlinuz"
    touch "$tree/etc/hostid" "$tree/hooks/zfs" "$tree/hooks/monarchy-unlock"
    [ "${3:-}" = nozfs ] || touch "$tree/usr/lib/modules/$2/zfs.ko.zst"
    echo "$tree" >"$BI_BOOT/initramfs-$1.img"
}
uninstall() { rm "$BI_MODULES/${1:?}/vmlinuz"; }
esp() { find "$BI_ESP/EFI/Linux" -type f -printf '%f\n' 2>/dev/null | sort | paste -sd' ' -; }
run() { (bi_main "$@") >"$tmp/out" 2>&1; }

box one
kernel linux-cachyos 7.3.9-1-cachyos
kernel linux-cachyos-lts 6.18.68-1-cachyos-lts
kernel linux-omarchy 7.3.10-4-omarchy
others="monarchy-linux-cachyos+3.efi monarchy-linux-cachyos-lts+3.efi"

run sync || fail "sync on an unmoved box failed"
[ -z "$(esp)" ] || fail "an unmoved box got files on its ESP: $(esp)"

touch "$BI_POST_HOOK"
live=pool/ROOT/other
run sync || fail "sync from a clone failed"
[ -z "$(esp)" ] || fail "a root that is not bootfs published: $(esp)"
live=pool/ROOT/root

run sync || fail "sync failed: $(cat "$tmp/out")"
[ "$(esp)" = "$others monarchy-linux-omarchy+3.efi" ] || fail "published '$(esp)'"
grep -qx -- '--cmdline=root=ZFS=pool/ROOT/root rw quiet' "$BI_ESP/EFI/Linux/monarchy-linux-omarchy+3.efi" \
    || fail "wrong command line in the image"
grep -q '^linux /EFI/zbm/vmlinuz-linux-cachyos-3.1.0_1$' "$BI_ESP/loader/entries/zfsbootmenu.conf" \
    || fail "the rollback entry does not start the newest ZFSBootMenu"

# A blessed image keeps its name; nothing is rewritten without a change.
good=$BI_ESP/EFI/Linux/monarchy-linux-omarchy.efi
mv "$BI_ESP/EFI/Linux/monarchy-linux-omarchy+3.efi" "$good"
run sync || fail "second sync failed"
[ "$(esp)" = "$others monarchy-linux-omarchy.efi" ] || fail "an unchanged image was republished: $(esp)"

# refuse <why>: a rebuilt image that is refused leaves the good one in place.
n=0
refuse() {
    local before
    before=$(cat "$good")
    n=$((n + 1))
    printf '%s\nbuild %s\n' "$tree" "$n" >"$BI_BOOT/initramfs-linux-omarchy.img"
    ! run post "" "$BI_BOOT/initramfs-linux-omarchy.img" || fail "published an image with $1"
    [ "$(esp)" = "$others monarchy-linux-omarchy.efi" ] || fail "with $1 the ESP became '$(esp)'"
    [ "$(cat "$good")" = "$before" ] || fail "an image with $1 replaced the good one"
}
mkdir -p "$tree$BI_ZFS_ETC"
echo other >"$tree$key"; refuse "a file at the key's path"; rm "$tree$key"
echo x >"$tree/etc/zfs/other.key"; refuse "another key in /etc/zfs"; rm "$tree/etc/zfs/other.key"
printf 'a\ncorrect horse\n' >"$tree/etc/innocent"; refuse "the key's contents in another file"; rm "$tree/etc/innocent"
: >"$key"; refuse "an empty key file to compare with"; printf 'correct horse' >"$key"
mv "$tree/hooks/monarchy-unlock" "$tmp/hook"; refuse "no unlock hook"; mv "$tmp/hook" "$tree/hooks/monarchy-unlock"
free=$((8 * 1048576)); refuse "no room on the ESP"; free=$((900 * 1048576))

run post "" "$BI_BOOT/initramfs-linux-omarchy.img" || fail "a clean rebuild was refused: $(cat "$tmp/out")"
[ "$(esp)" = "$others monarchy-linux-omarchy+3.efi" ] || fail "a clean rebuild left '$(esp)'"

# An upgrade whose ZFS module did not build: the old image's modules are gone,
# so it goes, and the fallback kernels are left to boot.
uninstall 7.3.10-4-omarchy
kernel linux-omarchy 7.4.0-1-omarchy nozfs
! run sync || fail "a kernel without ZFS counted as published"
[ "$(esp)" = "$others" ] || fail "after a failed DKMS build: $(esp)"

# The same with nothing else published keeps the only image there is.
box two
touch "$BI_POST_HOOK"
kernel linux-omarchy 7.3.10-4-omarchy
run sync || fail "publish on the second box failed: $(cat "$tmp/out")"
uninstall 7.3.10-4-omarchy
kernel linux-omarchy 7.4.0-1-omarchy nozfs
! run sync || fail "a kernel without ZFS counted as published"
[ "$(esp)" = "monarchy-linux-omarchy+3.efi" ] || fail "the last image was removed: '$(esp)'"
uninstall 7.4.0-1-omarchy
! run sync || fail "no kernels at all counted as success"
[ "$(esp)" = "monarchy-linux-omarchy+3.efi" ] || fail "no kernels found emptied the ESP: '$(esp)'"

echo "boot-image: passed"
