#!/usr/bin/env bash
# Moving a box to systemd-boot: the mkinitcpio.conf it writes, and that rEFInd
# goes only after a boot that proved the firmware starts systemd-boot by itself.
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../helpers.sh
source "$TEST_DIR/../helpers.sh"
# shellcheck source=../../lib/monarchy.sh
source "$REPO/lib/monarchy.sh"

tmp=$(mktemp -d)
trap 'rm -rf "${tmp:?}"' EXIT

want="base udev keyboard autodetect microcode kms modconf block keymap consolefont plymouth zfs monarchy-unlock filesystems"
cat >"$tmp/conf" <<'EOF'
MODULES=()
FILES=(/etc/zfs/zroot.key /etc/keep "/etc/zfs/zroot.key")
FILES+=(/etc/zfs/zroot.key)
FILES+=(/etc/also)
HOOKS=(base udev autodetect microcode kms modconf block keyboard keymap consolefont plymouth zfs filesystems)
EOF
monarchy_boot_conf "$tmp/conf" /etc/zfs/zroot.key >"$tmp/new" || fail "conf refused"
# shellcheck disable=SC2016 # expanded by the inner bash
got=$(bash -c 'source "$1"; echo "${HOOKS[*]}|${FILES[*]}"' _ "$tmp/new")
[ "$got" = "$want|/etc/keep /etc/also" ] || fail "conf: '$got'"
monarchy_boot_conf "$tmp/new" /etc/zfs/zroot.key | cmp -s - "$tmp/new" || fail "conf is not idempotent"
# shellcheck disable=SC2086 # split into hooks
[ "$(monarchy_hooks_insert_plymouth before $want)" = "$want" ] || fail "the splash step would reorder these hooks"
if monarchy_boot_hooks base udev autodetect filesystems >/dev/null; then fail "HOOKS without zfs accepted"; fi
got=$(monarchy_boot_hooks base udev zfs filesystems)
[ "$got" = "base udev keyboard zfs monarchy-unlock filesystems" ] || fail "no keyboard added: $got"

step() {
    local got
    got=$(monarchy_boot_step "${@:2}")
    [ "$got" = "$1" ] || fail "wanted $1 for (${*:2}), got $got"
}
#    want    entry order          current promoted boot refind
step trial   ""    0000,0003      0000    ""       b1   1
step trial   0006  0000,0003,0006 0000    ""       b1   1
step promote 0006  0000,0003,0006 0006    ""       b2   1
step wait    0006  0006,0000,0003 0006    b2       b2   1
step wait    0006  0006,0000,0003 0000    b2       b3   1
step drop    0006  0006,0000,0003 0006    b2       b3   1
step "done"  0006  0006,0003      0006    b2       b4   0

[ "$(monarchy_boot_order_first 0000,0003,0006 0006)" = 0006,0000,0003 ] || fail "boot order lost an entry"

table='BootCurrent: 0000
BootOrder: 0000,0003
Boot0000* rEFInd Boot Manager	HD(1,GPT,aaaa-1,0x800,0x200000)/\EFI\refind\refind_x64.efi
Boot0007* Other disk	HD(1,GPT,bbbb-2,0x800,0x200000)/\EFI\systemd\systemd-bootx64.efi
Boot000A* Ours	HD(1,GPT,AAAA-1,0x800,0x200000)/\EFI\SYSTEMD\SYSTEMD-BOOTX64.EFI'
got=$(monarchy_boot_entry '\efi\systemd\systemd-bootx64.efi' aaaa-1 <<<"$table")
[ "$got" = 000A ] || fail "wrong firmware entry: $got"

echo "boot-loader: passed"
