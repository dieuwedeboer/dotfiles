#!/usr/bin/env bash
set -e
[ "${VERBOSE:-0}" = 1 ] && set -x

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOTFILES_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=zbm/boot.sh
source "$SCRIPT_DIR/zbm/boot.sh"
# This runs as a subprocess of install.sh, not sourced into it, so it borrows
# the voice but not the ledger: a change made here is logged, and the parent's
# summary does not see it. Naming the step is household.sh's job, and so is
# anything a person has to be told about.
# shellcheck source=monarchy/common.sh
source "$SCRIPT_DIR/monarchy/common.sh"

monarchy_log "/etc drop-ins"
sudo mkdir -p /etc/sanoid
sudo cp -f "$DOTFILES_DIR/etc/sanoid/sanoid.conf" /etc/sanoid/sanoid.conf
# The install guard reads which kernels zfs-dkms builds for from this, so it
# lands before the hooks do.
sudo install -Dm644 "$DOTFILES_DIR/etc/dkms/zfs.conf" /etc/dkms/zfs.conf
sudo mkdir -p /etc/pacman.d/hooks
# The kernel hooks run this; install it first so no hook lands without it.
sudo install -Dm755 "$DOTFILES_DIR/lib/zfs-kernel.sh" /usr/local/lib/monarchy/zfs-kernel
sudo install -Dm755 "$DOTFILES_DIR/lib/boot-image.sh" /usr/local/lib/monarchy/boot-image
sudo cp -f "$DOTFILES_DIR"/etc/pacman.d/hooks/*.hook /etc/pacman.d/hooks/
# Their names before the 00- prefix moved them ahead of the removal hooks.
sudo rm -f /etc/pacman.d/hooks/zfs-kernel-guard.hook /etc/pacman.d/hooks/zfs-fallback-kernel.hook
sudo install -Dm644 "$DOTFILES_DIR/etc/systemd/system/systemd-journal-flush.service.d/monarchy-zfs-mount.conf" \
    /etc/systemd/system/systemd-journal-flush.service.d/monarchy-zfs-mount.conf
sudo systemctl daemon-reload

monarchy_log "ARC cap"
# Upstream's default zfs_arc_max is all of RAM. On a desktop the ARC then holds
# the memory while applications are pushed into zram, and every touch of a
# swapped page stalls the session. A quarter of RAM, with a 512 MiB floor:
# 64 GiB gets 16 GiB, 8 GiB gets 2 GiB. It is a fact about this box's RAM, so
# rerunning this after a RAM change recomputes it. tmpfiles writes it at boot
# and here, live, without an initramfs rebuild.
mem_bytes=$(awk '/^MemTotal:/ {print $2 * 1024}' /proc/meminfo)
arc_max=$(( mem_bytes / 4 ))
[ "$arc_max" -lt 536870912 ] && arc_max=536870912
arc_conf=/etc/tmpfiles.d/zfs-arc.conf
printf 'w /sys/module/zfs/parameters/zfs_arc_max - - - - %s\n' "$arc_max" \
    | sudo tee "$arc_conf" >/dev/null
sudo systemd-tmpfiles --create "$arc_conf"

monarchy_log "pre-update snapshot script"
sudo mkdir -p /root/.local/bin
sudo install -m 755 "$DOTFILES_DIR/home/.local/bin/zfs-snapshot-pre-update" /root/.local/bin/zfs-snapshot-pre-update.sh

monarchy_log "sanoid.timer"
sudo systemctl enable --now sanoid.timer

# The initramfs imports the root pool. With no cache file, or one naming only
# the root pool, this unit imports nothing, but it still pulls in
# systemd-udev-settle, which can take most of a second, and zfs-mount, so
# /home and the login screen, waits for that. A box whose cache names another
# pool keeps the unit, and gets it back once a second pool lands in the cache.
import_needed=0
if [ -s /etc/zfs/zpool.cache ]; then
    # An unreadable cache keeps the unit: it may name a pool this cannot see.
    cached_pools=$(sudo zdb -C -U /etc/zfs/zpool.cache 2>/dev/null \
        | sed -n "s/^    name: '\(.*\)'$/\1/p") || cached_pools=""
    if [ -z "$cached_pools" ] || grep -qvxF "${MONARCHY_ROOT_DATASET%%/*}" <<<"$cached_pools"; then
        import_needed=1
    fi
fi
if [ "$import_needed" = 0 ]; then
    if systemctl is-enabled --quiet zfs-import-cache.service 2>/dev/null; then
        monarchy_log "disable zfs-import-cache.service (no pool to import beyond the root pool)"
        sudo systemctl disable zfs-import-cache.service
    fi
elif ! systemctl is-enabled --quiet zfs-import-cache.service 2>/dev/null; then
    monarchy_log "enable zfs-import-cache.service (the cache names a pool besides the root pool)"
    sudo systemctl enable zfs-import-cache.service
fi

zbm_apply_quiet_boot
zbm_apply_versions

