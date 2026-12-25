#!/usr/bin/env bash
# Publishes one UKI per installed kernel to the ESP, for systemd-boot. ADR 0020.
#
# Installed to /usr/local/lib/monarchy/boot-image by lib/zfs.sh and run as root
# by mkinitcpio's post hook, a pacman hook and monarchy-boot-image.service,
# with nothing from this repo in scope. Every command is a no-op when
# /etc/monarchy/boot-loader says zfsbootmenu, and post and sync are until
# monarchy-update has started the move and installed the mkinitcpio hook: the
# images from before it hold the pool's key.
#
#   post VMLINUZ IMAGE   mkinitcpio has built IMAGE; publish its kernel.
#   sync                 publish every kernel, drop removed ones, refresh the
#                        loader and its other entries.
#   space                exit 0 when the ESP has room for a first publish.
#
# The ESP is unencrypted. bi_check_image is what keeps the pool's key off it.

BI_MARKER=${BI_MARKER:-/etc/monarchy/boot-loader}
BI_POST_HOOK=${BI_POST_HOOK:-/etc/initcpio/post/monarchy-boot-image}
BI_ESP=${BI_ESP:-/boot/efi}
BI_BOOT=${BI_BOOT:-/boot}
BI_MODULES=${BI_MODULES:-/usr/lib/modules}
BI_LOADER=${BI_LOADER:-/usr/lib/systemd/boot/efi/systemd-bootx64.efi}
BI_ZFS_ETC=${BI_ZFS_ETC:-/etc/zfs}
BI_ZBM_YAML=${BI_ZBM_YAML:-/etc/zfsbootmenu/config.yaml}
BI_TMP=${BI_TMP:-/var/tmp}
BI_LOCK=${BI_LOCK:-/run/monarchy-boot-image.lock}
BI_MARGIN=$((16 * 1024 * 1024))
BI_TRIES=3

# Stubbed by the tests.
bi_owned() { pacman -Qqo "$1" >/dev/null 2>&1; }
bi_unpack() { (cd "$2" && lsinitcpio -x "$1" >/dev/null); }
bi_ukify() { ukify "$@"; }
bi_esp_mounted() { [ "$(findmnt -n -o FSTYPE --mountpoint "$BI_ESP" 2>/dev/null | tail -n1)" = vfat ]; }
bi_esp_free() { df --output=avail -B1 "$BI_ESP" | tail -n1; }
bi_root() { findmnt -n -o SOURCE --mountpoint /; }
bi_zfs() { zfs get -H -o value "$1" "$2" 2>/dev/null; }
bi_bootfs() { zpool get -H -o value bootfs "$1" 2>/dev/null; }

bi_say() { printf 'boot-image: %s\n' "$*" >&2; }

bi_enabled() {
    local v=""
    [ -f "$BI_MARKER" ] && read -r v <"$BI_MARKER"
    [ "$v" != zfsbootmenu ]
}

# A snapshot or clone started from ZFSBootMenu must not repoint the ESP.
bi_is_live_root() {
    local root=$1 bootfs
    bootfs=$(bi_bootfs "${root%%/*}")
    [ -z "$bootfs" ] || [ "$bootfs" = - ] || [ "$bootfs" = "$root" ]
}

# "<pkgbase> <kver>" for every kernel a package owns.
bi_kernels() {
    local dir
    for dir in "$BI_MODULES"/*/; do
        dir=${dir%/}
        [ -e "$dir/vmlinuz" ] && [ -r "$dir/pkgbase" ] || continue
        bi_owned "$dir/vmlinuz" || continue
        printf '%s %s\n' "$(cat "$dir/pkgbase")" "${dir##*/}"
    done
}

bi_rank() {
    case $1 in
        linux-omarchy) echo 1 ;;
        *-lts) echo 3 ;;
        *) echo 2 ;;
    esac
}

bi_cmdline() {
    local root=$1 line
    line=$(bi_zfs org.zfsbootmenu:commandline "$root")
    [ "$line" = - ] && line=""
    case " $line " in
        *" rw "*) ;;
        *) line="rw${line:+ $line}" ;;
    esac
    printf 'root=ZFS=%s %s\n' "$root" "$line"
}

# The published file for a kernel, with or without its boot counter.
bi_published() {
    local f
    for f in "$BI_ESP/EFI/Linux/monarchy-$1.efi" "$BI_ESP/EFI/Linux/monarchy-$1"+*.efi; do
        [ -s "$f" ] && printf '%s\n' "$f"
    done
    return 0
}

bi_stamp_file() { printf '%s/loader/monarchy/%s\n' "$BI_ESP" "$1"; }

bi_keyfiles() {
    local encroot loc
    encroot=$(bi_zfs encryptionroot "$1")
    if [ -n "$encroot" ] && [ "$encroot" != - ]; then
        loc=$(bi_zfs keylocation "$encroot")
        case $loc in file://*) printf '%s\n' "${loc#file://}" ;; esac
    fi
    find "$BI_ZFS_ETC" -maxdepth 1 -name '*.key' 2>/dev/null
    return 0
}

# Prints why an initramfs may not go on the ESP; silent when it may.
bi_check_image() {
    local img=$1 kver=$2 root=$3 dir=$4 key need patterns
    bi_unpack "$img" "$dir" || { echo "it could not be unpacked"; return 1; }
    for need in etc/hostid hooks/zfs hooks/monarchy-unlock; do
        [ -e "$dir/$need" ] || { echo "it has no $need"; return 1; }
    done
    # /lib may be a link to usr/lib in the image, so look from its real top.
    [ -n "$(find "$dir/usr/lib/modules/$kver" -name 'zfs.ko*' -print -quit 2>/dev/null)" ] \
        || { echo "it has no ZFS module for $kver"; return 1; }
    if [ -n "$(find "$dir" -name '*.key' -path '*/etc/zfs/*' -print -quit)" ]; then
        echo "it contains a pool key"
        return 1
    fi
    while read -r key; do
        [ -n "$key" ] || continue
        [ ! -e "$dir/${key#/}" ] || { echo "it contains the pool key $key"; return 1; }
        [ -e "$key" ] || continue
        patterns=$(grep -av '^$' "$key") || { echo "the pool key $key could not be read to check for it"; return 1; }
        if grep -rqaxF -f <(printf '%s\n' "$patterns") "$dir"; then
            echo "it contains the contents of $key"
            return 1
        fi
    done < <(bi_keyfiles "$root" | sort -u)
    return 0
}

# Without $1's image: whether some other published kernel is still installed.
bi_other_published() {
    local base kver
    while read -r base kver; do
        [ "$base" = "$1" ] && continue
        [ -n "$(bi_published "$base")" ] || continue
        [ "$(sed -n 2p "$(bi_stamp_file "$base")" 2>/dev/null)" = "$kver" ] && return 0
    done < <(bi_kernels)
    return 1
}

bi_drop() {
    local f
    while read -r f; do
        [ -n "$f" ] && rm -f "$f"
    done < <(bi_published "$1")
    rm -f "$(bi_stamp_file "$1")"
}

# A new image cannot be published. The old one stays while its modules are
# still installed; after an upgrade they are not, and it goes if another
# kernel can boot.
bi_refused() {
    local base=$1 kver=$2 why=$3
    bi_say "$base $kver not published: $why"
    if [ -n "$(bi_published "$base")" ] \
        && [ "$(sed -n 2p "$(bi_stamp_file "$base")" 2>/dev/null)" != "$kver" ] \
        && bi_other_published "$base"; then
        bi_drop "$base"
        bi_say "removed the previous $base image; its modules are gone and another kernel boots"
    fi
    return 1
}

bi_publish() (
    base=$1 kver=$2 root=$3
    img=$BI_BOOT/initramfs-$base.img
    vmlinuz=$BI_MODULES/$kver/vmlinuz
    stamp_file=$(bi_stamp_file "$base")
    [ -s "$img" ] || { bi_refused "$base" "$kver" "there is no $img"; exit 1; }
    cmdline=$(bi_cmdline "$root")
    stamp=$({ cat "$vmlinuz" "$img"; printf '%s' "$cmdline"; } | sha256sum | cut -d' ' -f1)
    if [ -n "$(bi_published "$base")" ] && [ "$(sed -n 1p "$stamp_file" 2>/dev/null)" = "$stamp" ]; then
        exit 0
    fi

    work=$(mktemp -d "$BI_TMP/monarchy-boot.XXXXXX") || exit 1
    new=$BI_ESP/EFI/Linux/.monarchy-$base.new
    trap 'rm -rf "${work:?}"; rm -f "$new"' EXIT
    mkdir "$work/image"
    if ! why=$(bi_check_image "$img" "$kver" "$root" "$work/image"); then
        bi_refused "$base" "$kver" "$why"
        exit 1
    fi
    rm -rf "${work:?}/image"

    cat >"$work/os-release" <<EOF
ID=omarchy
IMAGE_ID=monarchy-$(bi_rank "$base")-$base
IMAGE_VERSION=${kver%%-*}
PRETTY_NAME="Omarchy ($base ${kver%%-*})"
EOF
    : >"$work/ukify.conf"
    if ! bi_ukify build --config="$work/ukify.conf" --linux="$vmlinuz" --initrd="$img" \
        --cmdline="$cmdline" --uname="$kver" --os-release="@$work/os-release" \
        --output="$work/uki.efi" >/dev/null || [ ! -s "$work/uki.efi" ]; then
        bi_refused "$base" "$kver" "ukify failed"
        exit 1
    fi

    mkdir -p "$BI_ESP/EFI/Linux" "${stamp_file%/*}"
    size=$(stat -c %s "$work/uki.efi")
    if [ "$(bi_esp_free)" -lt $((size + BI_MARGIN)) ]; then
        bi_refused "$base" "$kver" "the ESP has $(($(bi_esp_free) / 1048576)) MiB free and this needs $(((size + BI_MARGIN) / 1048576))"
        exit 1
    fi
    if ! { cp "$work/uki.efi" "$new" && sync "$new" && cmp -s "$work/uki.efi" "$new"; }; then
        bi_refused "$base" "$kver" "writing to the ESP failed"
        exit 1
    fi
    old=$(bi_published "$base")
    target=$BI_ESP/EFI/Linux/monarchy-$base+$BI_TRIES.efi
    mv -f "$new" "$target" || exit 1
    while read -r f; do
        [ -z "$f" ] || [ "$f" = "$target" ] || rm -f "$f"
    done <<<"$old"
    printf '%s\n%s\n' "$stamp" "$kver" >"$stamp_file"
    sync "$target" "$stamp_file"
    bi_say "published $base $kver ($((size / 1048576)) MiB)"
)

bi_copy() {
    [ -f "$1" ] || return 1
    cmp -s "$1" "$2" && return 0
    mkdir -p "${2%/*}"
    cp "$1" "$2.new" && sync "$2.new" && mv -f "$2.new" "$2"
}

bi_write() {
    local tmp
    tmp=$(mktemp "$BI_TMP/monarchy-boot.XXXXXX") || return 1
    cat >"$tmp"
    bi_copy "$tmp" "$1"
    rm -f "$tmp"
}

bi_zbm_entry() {
    local init kern ver opts entry=$BI_ESP/loader/entries/zfsbootmenu.conf
    while read -r init; do
        ver=${init##*/initramfs-}
        ver=${ver%.img}
        for kern in "$BI_ESP"/EFI/zbm/vmlinuz*-"$ver"; do
            [ -s "$kern" ] && break 2
        done
    done < <(find "$BI_ESP/EFI/zbm" -maxdepth 1 -name 'initramfs-*.img' -size +0 2>/dev/null | sort -Vr)
    if [ ! -s "${kern:-}" ]; then
        bi_say "no ZFSBootMenu image in $BI_ESP/EFI/zbm; there is no menu entry to roll back with"
        return 1
    fi
    opts=$(sed -n 's/^[[:space:]]*CommandLine:[[:space:]]*//p' "$BI_ZBM_YAML" 2>/dev/null | head -n1)
    bi_write "$entry" <<EOF
title ZFSBootMenu (snapshots and rollback)
version $ver
sort-key zz-zfsbootmenu
linux /EFI/zbm/${kern##*/}
initrd /EFI/zbm/${init##*/}
options ${opts:-ro quiet loglevel=0}
EOF
}

bi_loader() {
    bi_copy "$BI_LOADER" "$BI_ESP/EFI/systemd/systemd-bootx64.efi" \
        || { bi_say "could not install systemd-boot from $BI_LOADER"; return 1; }
    if [ ! -f "$BI_ESP/loader/loader.conf" ]; then
        bi_write "$BI_ESP/loader/loader.conf" <<'EOF'
# Hold Space while the machine starts for the menu.
timeout 0
editor no
EOF
    fi
    if [ -f "$BI_BOOT/memtest86+/memtest86x64.efi" ]; then
        bi_copy "$BI_BOOT/memtest86+/memtest86x64.efi" "$BI_ESP/EFI/tools/memtest86.efi" || true
        bi_write "$BI_ESP/loader/entries/memtest86.conf" <<'EOF'
title Memory test
sort-key zz-memtest
efi /EFI/tools/memtest86.efi
EOF
    fi
    bi_zbm_entry
}

bi_sync() {
    local root=$1 kernels base kver f status=0
    kernels=$(bi_kernels)
    [ -n "$kernels" ] || { bi_say "no installed kernels found; the ESP is left alone"; return 1; }
    while read -r base kver; do
        bi_publish "$base" "$kver" "$root" || status=1
    done <<<"$kernels"
    for f in "$BI_ESP"/loader/monarchy/*; do
        [ -f "$f" ] || continue
        base=${f##*/}
        grep -q "^$base " <<<"$kernels" && continue
        if bi_other_published "$base"; then
            bi_drop "$base"
            bi_say "removed $base; it is no longer installed"
        fi
    done
    # rEFInd offers any loader it finds. One with no kernel behind it starts
    # the memory test.
    if ! compgen -G "$BI_ESP/EFI/Linux/monarchy-*.efi" >/dev/null; then
        bi_say "no kernel is published; systemd-boot is not installed"
        return 1
    fi
    bi_loader || status=1
    return "$status"
}

# Room for every kernel's UKI plus one more, staged beside the one it replaces.
bi_space() {
    local base kver size sum=0 max=0 have=0 free need f
    while read -r base kver; do
        size=$(($(stat -c %s "$BI_MODULES/$kver/vmlinuz") + $(stat -c %s "$BI_BOOT/initramfs-$base.img" 2>/dev/null || echo 0) + 1048576))
        sum=$((sum + size))
        [ "$size" -le "$max" ] || max=$size
        while read -r f; do
            [ -z "$f" ] || have=$((have + $(stat -c %s "$f")))
        done < <(bi_published "$base")
    done < <(bi_kernels)
    free=$(bi_esp_free)
    need=$((sum + max + BI_MARGIN - have))
    bi_say "ESP: $((free / 1048576)) MiB free, $((need > 0 ? need / 1048576 : 0)) MiB needed"
    [ "$free" -ge "$need" ]
}

bi_main() {
    local cmd=${1:-} root base kver
    case $cmd in post | sync | space) ;; *)
        echo "usage: boot-image post VMLINUZ IMAGE | sync | space" >&2
        return 2
        ;;
    esac
    bi_enabled || return 0
    [ "$cmd" = space ] || [ -e "$BI_POST_HOOK" ] || return 0
    if [ "$cmd" = post ]; then
        base=${3##*/initramfs-}
        base=${base%.img}
        [ "${3:-}" = "$BI_BOOT/initramfs-$base.img" ] || return 0
    fi
    bi_esp_mounted || { bi_say "the ESP is not mounted at $BI_ESP; nothing published"; return 1; }
    root=$(bi_root)
    bi_is_live_root "$root" || { bi_say "$root is not the pool's bootfs; the ESP is left alone"; return 0; }
    exec 9>"$BI_LOCK"
    flock -w 300 9 || { bi_say "another publish is still running"; return 1; }
    case $cmd in
        space) bi_space ;;
        sync) bi_sync "$root" ;;
        post)
            kver=$(bi_kernels | awk -v b="$base" '$1 == b { print $2 }' | sort -V | tail -n1)
            [ -n "$kver" ] || return 0
            bi_publish "$base" "$kver" "$root"
            ;;
    esac
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    set -uo pipefail
    shopt -s nullglob
    bi_main "$@"
fi
