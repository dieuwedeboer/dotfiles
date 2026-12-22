#!/usr/bin/env bash
# The initramfs hook that asks for the pool's passphrase. If it gives up or
# prompts where nobody can type, the box does not boot.
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../helpers.sh
source "$TEST_DIR/../helpers.sh"

tmp=$(mktemp -d)
trap 'rm -rf "${tmp:?}"' EXIT
mkdir "$tmp/bin"
cat >"$tmp/bin/zpool" <<'E2'
#!/bin/sh
case $1 in
    list) [ -e "$T/imported" ] ;;
    import) echo "zpool $*" >>"$T/log"; [ ! -e "$T/broken" ] && : >"$T/imported" ;;
esac
E2
cat >"$tmp/bin/zfs" <<'E2'
#!/bin/sh
case "$*" in
    *encryptionroot*) echo pool ;;
    *keystatus*) if [ -e "$T/unlocked" ]; then echo available; else echo unavailable; fi ;;
    "load-key -L prompt pool") echo console >>"$T/log"; : >"$T/unlocked" ;;
esac
E2
cat >"$tmp/bin/plymouth" <<'E2'
#!/bin/sh
case $1 in
    --ping) [ -e "$T/splash" ] && [ ! -e "$T/quit" ] ;;
    quit) : >"$T/quit"; echo quit >>"$T/log" ;;
    ask-for-password)
        echo splash >>"$T/log"
        [ "$(grep -c splash "$T/log")" -lt "$RIGHT" ] || : >"$T/unlocked" ;;
esac
E2
# shellcheck disable=SC2016 # expanded by the stub
printf '#!/bin/sh\necho reboot >>"$T/log"\n' >"$tmp/bin/reboot"
printf '#!/bin/sh\n' >"$tmp/bin/sleep"
chmod +x "$tmp"/bin/*

# expect <log> <right attempt> [state...]: runs the hook on a fresh machine.
expect() {
    local want=$1 right=$2 dir got f
    shift 2
    dir=$(mktemp -d "$tmp/run.XXXX")
    : >"$dir/log"
    for f in "$@"; do : >"$dir/$f"; done
    # shellcheck disable=SC2016 # expanded by the inner shell
    T=$dir RIGHT=$right PATH="$tmp/bin:$PATH" timeout 10 bash --posix -c '
        root=ZFS=pool/ROOT/root rwopt=rw zfs_force=
        launch_interactive_shell() { echo shell >>"$T/log"; }
        . "$1"; run_hook' _ "$REPO/etc/initcpio/hooks/monarchy-unlock" </dev/null >/dev/null 2>&1 || true
    got=$(paste -sd, "$dir/log")
    [ "$got" = "$want" ] || fail "with '$*', right on try $right: wanted '$want', got '$got'"
}

import="zpool import -N pool"
expect "$import,splash" 1 splash
expect "$import,splash,splash,splash" 3 splash
expect "$import,splash,splash,splash,quit,console" 9 splash
expect "$import,console" 1
expect "" 1 splash imported unlocked
expect "$import,quit,reboot" 1 splash broken

echo "unlock-hook: passed"
