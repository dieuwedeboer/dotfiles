# shellcheck shell=bash
# Sourced into one shell by lib/monarchy.sh; common.sh state is in scope.
# shellcheck disable=SC2154
#
# Moves a box from rEFInd and ZFSBootMenu to systemd-boot, one monarchy-update
# at a time. ADR 0020. This is the default. /etc/monarchy/boot-loader is a
# box's own choice: when it says zfsbootmenu nothing here runs.
#
#   trial     systemd-boot is on the ESP and starts once, through BootNext.
#             rEFInd is still first, so a reset after a failed trial finds it.
#   promote   This boot came through systemd-boot: it goes first, rEFInd second.
#   drop      A later boot came through it from the boot order: rEFInd goes.

MONARCHY_BOOT_FILE="${MONARCHY_BOOT_FILE:-/etc/monarchy/boot-loader}"
MONARCHY_BOOT_STATE="${MONARCHY_BOOT_STATE:-/var/lib/monarchy/boot-promoted}"
MONARCHY_BOOT_IMAGE="${MONARCHY_BOOT_IMAGE:-/usr/local/lib/monarchy/boot-image}"
MONARCHY_BOOT_SNAPSHOT=before-systemd-boot
MONARCHY_BOOT_LABEL="Omarchy (systemd-boot)"

monarchy_boot_loader() {
    local v=""
    [ -f "$MONARCHY_BOOT_FILE" ] && read -r v <"$MONARCHY_BOOT_FILE"
    case "$v" in
        zfsbootmenu) echo zfsbootmenu ;;
        *) echo systemd-boot ;;
    esac
}

# The HOOKS a box that unlocks its own pool needs. keyboard goes before
# autodetect: after it, the image has drivers only for keyboards that were
# plugged in when it was built, and no other can type the passphrase.
monarchy_boot_hooks() {
    local h
    local -a new=()
    for h in "$@"; do
        case $h in
            keyboard | plymouth | monarchy-unlock) continue ;;
            autodetect) new+=(keyboard autodetect) ;;
            zfs)
                [[ " $* " != *" plymouth "* ]] || new+=(plymouth)
                new+=(zfs monarchy-unlock)
                ;;
            *) new+=("$h") ;;
        esac
    done
    [[ " ${new[*]} " == *" zfs monarchy-unlock "* ]] || return 1
    if [[ " ${new[*]} " != *" keyboard "* ]]; then
        h="${new[*]}"
        # shellcheck disable=SC2206 # split into hooks
        new=(${h/ zfs / keyboard zfs })
    fi
    printf '%s\n' "${new[*]}"
}

# mkinitcpio.conf $1 with those HOOKS and without the pool's key in FILES.
monarchy_boot_conf() {
    local conf=$1 key=${2:-$MONARCHY_ZFS_KEYFILE} line inner hooks
    line=$(grep -E '^HOOKS=\(' "$conf" | tail -n 1)
    inner=${line#HOOKS=(}
    inner=${inner%)*}
    # shellcheck disable=SC2086 # split into hooks
    hooks=$(monarchy_boot_hooks $inner) || return 1
    awk -v hooks="HOOKS=($hooks)" -v key="$key" '
        /^HOOKS=\(/ { print hooks; next }
        /^FILES\+?=\(.*\)/ {
            open = index($0, "(")
            head = substr($0, 1, open)
            body = substr($0, open + 1)
            sub(/\).*$/, "", body)
            n = split(body, f, /[ \t]+/)
            out = ""
            for (i = 1; i <= n; i++) {
                bare = f[i]
                gsub(/["\047]/, "", bare)
                if (bare != "" && bare != key) out = out (out == "" ? "" : " ") f[i]
            }
            if (out == "" && head ~ /\+/) next
            print head out ")"
            next
        }
        { print }
    ' "$conf"
}

# The number of the firmware entry that starts $1 on partition $2, from
# `efibootmgr` on stdin. A disk cloned to another box carries the same path.
monarchy_boot_entry() {
    # Through the environment: awk -v would eat the path's backslashes.
    path=${1,,} part=${2,,} awk '
        /^Boot[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]/ {
            l = tolower($0)
            if (index(l, ENVIRON["path"]) && index(l, ENVIRON["part"])) { print substr($0, 5, 4); exit }
        }'
}

# What to do next. $1 our entry, $2 the boot order, $3 the entry this boot
# came from, $4 the boot that promoted us, $5 this boot, $6 rEFInd is here.
monarchy_boot_step() {
    local num=$1 order=$2 current=$3 promoted=$4 boot=$5 refind=$6
    if [ -z "$num" ]; then
        echo trial
    elif [ "${order%%,*}" != "$num" ]; then
        if [ "$current" = "$num" ]; then echo promote; else echo trial; fi
    elif [ "$refind" != 1 ]; then
        echo "done"
    elif [ "$current" = "$num" ] && [ "$promoted" != "$boot" ]; then
        echo drop
    else
        echo wait
    fi
}

# $2 first in the boot order $1, once.
monarchy_boot_order_first() {
    local n out=$2
    for n in ${1//,/ }; do
        [ "$n" = "$2" ] || out="$out,$n"
    done
    printf '%s\n' "$out"
}

monarchy_boot_install_file() {
    if monarchy_install_if_changed "$1" "$MONARCHY_DOTFILES/$2" "/$2"; then
        MONARCHY_BOOT_REBUILD=1
        monarchy_changed "installed /$2"
    fi
}

# Images inside the pool with the key in them, for ZFSBootMenu to start if the
# unlock hook turns out not to work. pre-update snapshots are pruned; this is not.
monarchy_boot_snapshot() {
    local snap="$MONARCHY_ROOT_DATASET@$MONARCHY_BOOT_SNAPSHOT"
    zfs list -H -t snapshot "$snap" >/dev/null 2>&1 && return 0
    monarchy_sudo zfs snapshot "$snap" || monarchy_die "could not snapshot $snap; nothing changed"
    monarchy_changed "took $snap, the way back from ZFSBootMenu's menu"
}

# mkinitcpio exits 1 when any image had an error, a module missing from one
# kernel included, and still writes that image. A kernel the NVIDIA driver does
# not build for would otherwise stop the move with the images half changed.
# What reaches the ESP is checked by boot-image, not by this.
monarchy_boot_rebuild() {
    local stamp base img stale=""
    stamp=$(mktemp)
    if ! monarchy_sudo mkinitcpio -P; then
        for base in "${MONARCHY_MODULES:-/usr/lib/modules}"/*/pkgbase; do
            [ -r "$base" ] || continue
            img=${MONARCHY_BOOT_DIR:-/boot}/initramfs-$(cat "$base").img
            [ "$img" -nt "$stamp" ] || stale="$stale $img"
        done
        if [ -n "$stale" ]; then
            rm -f "$stamp"
            return 1
        fi
        monarchy_warn "mkinitcpio reported errors (see above) but wrote every image"
    fi
    rm -f "$stamp"
}

# HOOKS with Omarchy's omarchy-kms for kms where MODULES loads the NVIDIA
# driver: kms adds nouveau's firmware, about 107 MiB in every image.
monarchy_boot_slim_conf() {
    local conf=$1 dir=${2:-/etc/mkinitcpio.conf.d}
    # shellcheck disable=SC2016 # expanded by the inner bash
    bash -c 'source "$1" || exit 1
        for f in "$2"/*.conf; do [ -f "$f" ] && { source "$f" || exit 1; }; done
        [[ " ${MODULES[*]} " == *" nvidia "* ]]' _ "$conf" "$dir" || return 1
    sed -E '/^HOOKS=\(/ s/([( ])kms([ )])/\1omarchy-kms\2/' "$conf"
}

# Before the space check, which measures the images as they are. The key is
# still in them, so a box that stops here boots from ZFSBootMenu as before.
monarchy_boot_slim() {
    local conf=$MONARCHY_MKINITCPIO_CONF tmp
    [ -f /etc/initcpio/install/omarchy-kms ] || return 0
    tmp=$(mktemp)
    if monarchy_boot_slim_conf "$conf" >"$tmp" && ! cmp -s "$tmp" "$conf"; then
        monarchy_boot_snapshot
        monarchy_sudo cp "$tmp" "$conf"
        monarchy_changed "left nouveau's firmware out of the initramfs; this box uses the NVIDIA driver"
        monarchy_boot_rebuild \
            || monarchy_die "mkinitcpio failed; do not reboot before it succeeds. $MONARCHY_ROOT_DATASET@$MONARCHY_BOOT_SNAPSHOT still boots from ZFSBootMenu"
    fi
    rm -f "$tmp"
}

monarchy_boot_images() {
    local conf=$MONARCHY_MKINITCPIO_CONF tmp
    MONARCHY_BOOT_REBUILD=0
    tmp=$(mktemp)
    if ! monarchy_boot_conf "$conf" >"$tmp"; then
        rm -f "$tmp"
        monarchy_die "no zfs in HOOKS in $conf; not moving to systemd-boot"
    fi
    if ! cmp -s "$tmp" "$conf"; then
        monarchy_boot_snapshot
        monarchy_boot_install_file 755 etc/initcpio/hooks/monarchy-unlock
        monarchy_boot_install_file 755 etc/initcpio/install/monarchy-unlock
        monarchy_boot_install_file 755 etc/initcpio/post/monarchy-boot-image
        monarchy_sudo cp "$tmp" "$conf"
        monarchy_changed "took the pool's key out of the initramfs; it asks for the passphrase now"
        MONARCHY_BOOT_REBUILD=1
    else
        monarchy_boot_install_file 755 etc/initcpio/hooks/monarchy-unlock
        monarchy_boot_install_file 755 etc/initcpio/install/monarchy-unlock
        monarchy_boot_install_file 755 etc/initcpio/post/monarchy-boot-image
    fi
    rm -f "$tmp"
    if [ "$MONARCHY_BOOT_REBUILD" = 1 ]; then
        monarchy_boot_rebuild \
            || monarchy_die "mkinitcpio failed; do not reboot before it succeeds. $MONARCHY_ROOT_DATASET@$MONARCHY_BOOT_SNAPSHOT still boots from ZFSBootMenu"
    fi
    monarchy_sudo "$MONARCHY_BOOT_IMAGE" sync
}

monarchy_boot_switch() {
    local esp_dev part num table order current promoted="" boot refind=0 step n
    if ! command -v ukify >/dev/null 2>&1; then
        monarchy_warn "systemd-ukify is not installed; still on rEFInd and ZFSBootMenu"
        return 0
    fi
    monarchy_boot_slim
    # Before the key moves: the pool's images and the ESP agree or neither moves.
    if ! monarchy_sudo "$MONARCHY_BOOT_IMAGE" space; then
        monarchy_warn "the ESP has no room for every kernel; still on the previous boot loader"
        return 0
    fi
    if ! monarchy_boot_images; then
        monarchy_warn "not every kernel is on the ESP (see above); the firmware's boot order is left alone"
        return 0
    fi
    # A root that is not the pool's bootfs publishes nothing, and says so.
    if ! compgen -G "$MONARCHY_ESP/EFI/Linux/monarchy-*.efi" >/dev/null; then
        monarchy_warn "no kernel is on the ESP; the firmware's boot order is left alone"
        return 0
    fi
    if monarchy_install_if_changed 644 "$MONARCHY_DOTFILES/etc/systemd/system/monarchy-boot-image.service" \
        /etc/systemd/system/monarchy-boot-image.service; then
        monarchy_sudo systemctl daemon-reload
    fi
    systemctl is-enabled --quiet monarchy-boot-image.service 2>/dev/null \
        || monarchy_sudo systemctl enable monarchy-boot-image.service

    esp_dev=$(findmnt -n -o SOURCE --mountpoint "$MONARCHY_ESP")
    part=$(lsblk -dno PARTUUID "$esp_dev")
    [ -n "$part" ] || monarchy_die "cannot tell which partition $MONARCHY_ESP is"
    table=$(efibootmgr) || monarchy_die "efibootmgr cannot read the firmware's boot entries"
    num=$(monarchy_boot_entry '\efi\systemd\systemd-bootx64.efi' "$part" <<<"$table")
    order=$(sed -n 's/^BootOrder: //p' <<<"$table")
    current=$(sed -n 's/^BootCurrent: //p' <<<"$table")
    boot=$(cat /proc/sys/kernel/random/boot_id)
    [ -f "$MONARCHY_BOOT_STATE" ] && read -r promoted <"$MONARCHY_BOOT_STATE"
    [ ! -d "$MONARCHY_REFIND_DIR" ] || refind=1

    step=$(monarchy_boot_step "$num" "$order" "$current" "$promoted" "$boot" "$refind")
    case $step in
        trial)
            if [ -z "$num" ]; then
                monarchy_sudo efibootmgr --quiet --create-only \
                    --disk "/dev/$(lsblk -dno PKNAME "$esp_dev")" --part "$(lsblk -dno PARTN "$esp_dev")" \
                    --label "$MONARCHY_BOOT_LABEL" --loader '\EFI\systemd\systemd-bootx64.efi' >/dev/null \
                    || monarchy_die "the firmware refused a boot entry; it still starts the previous boot loader"
                num=$(efibootmgr | monarchy_boot_entry '\efi\systemd\systemd-bootx64.efi' "$part")
                [ -n "$num" ] || monarchy_die "the firmware did not keep the new boot entry; it still starts the previous boot loader"
            fi
            # Last in the order: some firmware ignores BootNext for an entry
            # that is not in it.
            [[ ",$order," == *",$num,"* ]] \
                || monarchy_sudo efibootmgr --quiet --bootorder "${order:+$order,}$num" >/dev/null
            monarchy_sudo efibootmgr --quiet --bootnext "$num" >/dev/null
            monarchy_changed "the next boot tries systemd-boot, once. If it fails, reset: the one after is as before. If it works, run monarchy-update again"
            ;;
        promote)
            monarchy_sudo efibootmgr --quiet --bootorder "$(monarchy_boot_order_first "$order" "$num")" >/dev/null
            [ -e "$MONARCHY_ESP/EFI/BOOT/BOOTX64.EFI" ] \
                || monarchy_sudo install -Dm644 "$MONARCHY_ESP/EFI/systemd/systemd-bootx64.efi" "$MONARCHY_ESP/EFI/BOOT/BOOTX64.EFI"
            monarchy_sudo mkdir -p "$(dirname "$MONARCHY_BOOT_STATE")"
            printf '%s\n' "$boot" | monarchy_sudo tee "$MONARCHY_BOOT_STATE" >/dev/null
            monarchy_changed "systemd-boot is first in the boot order. Reboot, then run monarchy-update once more to remove rEFInd"
            ;;
        drop)
            [ -s "$MONARCHY_ESP/loader/entries/zfsbootmenu.conf" ] \
                || monarchy_die "systemd-boot has no ZFSBootMenu entry; keeping rEFInd"
            while read -r n; do
                [ -n "$n" ] || continue
                monarchy_sudo efibootmgr --quiet --bootnum "$n" --delete-bootnum >/dev/null </dev/null
            done < <(awk '/^Boot[0-9A-Fa-f]{4}/ && tolower($0) ~ /refind_x64\.efi/ { print substr($0, 5, 4) }' <<<"$table")
            monarchy_sudo rm -rf "${MONARCHY_REFIND_DIR:?}"
            monarchy_sudo rm -f /boot/refind_linux.conf
            ! monarchy_pkg_exactly refind || monarchy_sudo pacman -R --noconfirm refind
            monarchy_changed "removed rEFInd"
            ;;
        wait) monarchy_log "systemd-boot is first; rEFInd goes on the first update after a boot that came through it" ;;
        done) monarchy_log "systemd-boot starts this box" ;;
    esac
}
