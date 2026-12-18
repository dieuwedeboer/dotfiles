#!/usr/bin/env bash
# omarchy-base rows install unless one sits on a brick path nobody has read.
# A display manager or kernel slipping in unread can leave a box without a
# greeter or without a bootable root pool. ADR 0010.
#
# No sudo, no network. A temp package tree.
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../helpers.sh
source "$TEST_DIR/../helpers.sh"
# shellcheck source=../../lib/monarchy.sh
source "$REPO/lib/monarchy.sh"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
MONARCHY_SRC="$tmp/src"
mkdir -p "$MONARCHY_SRC/install"
export MONARCHY_LOG="$tmp/log"
# Read by monarchy_check_packages_deny.
# shellcheck disable=SC2034
MONARCHY_PKG_DENY=(plasma-login-manager tldr snapper limine limine-mkinitcpio-hook
    limine-snapper-sync omarchy-dev omarchy-settings omarchy-settings-dev ufw-docker)
# shellcheck disable=SC2034
MONARCHY_PKG_ALLOW=(sddm)

base() { printf '%s\n' "$@" >"$MONARCHY_SRC/install/omarchy-base.packages"; }

# Rows nobody has listed anywhere are installed, not held. The leaves list
# is what gets installed, so it is what is asserted on.
base btop disktree-bin linux-firmware sddm limine ufw-docker
monarchy_hold_unclassified
leaves=$(monarchy_filtered_packages | paste -sd' ')
[ "$leaves" = "btop disktree-bin linux-firmware sddm" ] \
    || fail "ordinary rows: leaves are '$leaves'"

# A brick-path row nobody has read no longer stops the run. It is held back
# from the leaves until packages.deny or packages.allow names it.
for row in linux-omarchy greetd grub zfs-utils omarchy tlp snap-pac; do
    # shellcheck disable=SC2034
    MONARCHY_PKG_DENY=(plasma-login-manager tldr snapper limine limine-mkinitcpio-hook
        limine-snapper-sync omarchy-dev omarchy-settings omarchy-settings-dev ufw-docker)
    base btop "$row"
    monarchy_hold_unclassified
    leaves=$(monarchy_filtered_packages | paste -sd' ')
    [ "$leaves" = "btop sddm" ] || fail "installed $row unread; leaves are '$leaves'"
done

echo "base package tests passed"
