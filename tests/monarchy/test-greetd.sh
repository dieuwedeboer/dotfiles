#!/usr/bin/env bash
# One login screen per person (lib/monarchy/greetd.sh). What is covered is what
# strands someone: a person with a VT whose greetd does not start the greeter
# for them, a greeter that signs anyone in without a password, a bad row taking
# a VT from someone else, and a greeter copy built from an Omarchy release it
# no longer fits.
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../helpers.sh
source "$TEST_DIR/../helpers.sh"
# shellcheck source=../../lib/monarchy/common.sh
source "$LIB/common.sh"
# shellcheck source=../../lib/monarchy/ui.sh
source "$LIB/ui.sh"
# shellcheck source=../../lib/monarchy/users.sh
source "$LIB/users.sh"
# shellcheck source=../../lib/monarchy/greetd.sh
source "$LIB/greetd.sh"

tree=$(require_omarchy_tree)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# The accounts exist as far as the code can tell; none of them are real.
getent() {
    case "$2" in
        dad) echo "dad:x:1000:1000:Dad,,,:/home/dad:/bin/bash" ;;
        mum) echo "mum:x:1001:1001::/home/mum:/bin/bash" ;;
        kid1) echo "kid1:x:1002:1002:Kid One:/home/kid1:/bin/bash" ;;
        kid2) echo "kid2:x:1003:1003::/home/kid2:/bin/bash" ;;
        *) return 2 ;;
    esac
}

export MONARCHY_USERS_CONF="$tmp/users.conf"
export MONARCHY_GREETD_DIR="$tmp/greetd"
export MONARCHY_GREETER_DIR="$tmp/greeter"
export MONARCHY_SPLASH="$tree/default/splash"
mkdir -p "$MONARCHY_GREETD_DIR"

# One row in the shape every box's file had before roles went, "<user>
# <role> [<vt>]": those files are still out there, and a VT misread from one
# is a person with no login screen.
cat >"$MONARCHY_USERS_CONF" <<'CONF'
# comment
dad      1
mum      queen 2
kid1     3
kid2     3
ghost    4
guest1   6
guest2   serf
guest3
CONF

got=$(monarchy_user_vts 2>/dev/null)
[ "$got" = $'1 dad\n2 mum\n3 kid1' ] || fail "VTs: '$got'"

# --- configs ---------------------------------------------------------------

monarchy_install_greetd_configs >/dev/null
for pair in "1 dad" "2 mum" "3 kid1"; do
    vt=${pair% *} user=${pair#* }
    f=$(monarchy_greetd_config_path "$vt")
    [ -f "$f" ] || fail "no config for VT $vt"
    grep -qx "vt = $vt" "$f" || fail "VT $vt's config is for another VT"
    grep -qxF "command = \"$MONARCHY_GREETER_DIR/greeter $user\"" "$f" || fail "VT $vt's greeter is not for its account"
    grep -qx 'user = "greeter"' "$f" || fail "VT $vt's greeter does not run as greeter"
    if [ "$vt" = 1 ]; then
        ! grep -q '^switch' "$f" || fail "VT 1 must switch to itself at boot"
    else
        grep -qx 'switch = false' "$f" || fail "VT $vt would take the screen at boot"
    fi
done
[ "$(monarchy_greetd_config_path 1)" = "$MONARCHY_GREETD_DIR/config.toml" ] || fail "VT 1 is not greetd.service's config"
if grep -l '^\[initial_session\]' "$MONARCHY_GREETD_DIR"/*.toml >/dev/null 2>&1; then
    fail "a config signs someone in without a password"
fi
[ ! -e "$MONARCHY_GREETD_DIR/monarchy-vt4.toml" ] || fail "an account that does not exist got a login screen"

# A VT given up takes its config with it.
sed -i '/^kid/d' "$MONARCHY_USERS_CONF"
monarchy_install_greetd_configs >/dev/null 2>&1
[ ! -e "$MONARCHY_GREETD_DIR/monarchy-vt3.toml" ] || fail "VT 3's config outlived its row"

# Nobody on VT 1: the screen at boot would be nobody's.
printf 'mum 2\n' >"$MONARCHY_USERS_CONF"
if ( monarchy_greetd_apply ) >/dev/null 2>&1; then fail "applied with nobody on VT 1"; fi

# --- the greeter copy --------------------------------------------------------

printf 'dad 1\nmum 2\n' >"$MONARCHY_USERS_CONF"
# Built in a scratch folder and moved into place, as install does; the
# scratch folder is gone by the time greetd runs it.
monarchy_build_greeter "$tmp/scratch" "$MONARCHY_GREETER_DIR"
mv "$tmp/scratch" "$MONARCHY_GREETER_DIR"
bash -n "$MONARCHY_GREETER_DIR/greeter" || fail "the greeter script does not parse"
lua=$(sed -n '/^exec /s/.*--config \([^ ]*\).*/\1/p' "$MONARCHY_GREETER_DIR/greeter")
[ "$lua" = "$MONARCHY_GREETER_DIR/greeter.lua" ] || fail "the greeter runs '$lua', not its own greeter.lua"
[ -f "$lua" ] || fail "the greeter.lua the greeter runs does not exist: $lua"
qml=$(sed -n 's/.*quickshell --path \([^ ";]*\).*/\1/p' "$lua")
[ "$qml" = "$MONARCHY_GREETER_DIR/ui/greeter.qml" ] || fail "greeter.lua runs '$qml', not its own greeter.qml"
[ -f "$qml" ] || fail "the greeter.qml greeter.lua runs does not exist: $qml"
[ -e "$MONARCHY_GREETER_DIR/ui/Splash.qml" ] || fail "the rest of ui/ is not linked"

# The keys to each person's screen, as the script would export them.
# shellcheck disable=SC2016 # expanded by the inner shell
people=$(bash -c 'eval "$(grep "^export MONARCHY_PEOPLE=" "$1")"; printf %s "$MONARCHY_PEOPLE"' _ "$MONARCHY_GREETER_DIR/greeter")
[ "$people" = '[{"vt":1,"user":"dad","name":"Dad"},{"vt":2,"user":"mum","name":"mum"}]' ] || fail "people: '$people'"

# An Omarchy splash that no longer has the field the names hang from.
cp -a "$MONARCHY_SPLASH" "$tmp/splash"
sed -i '/^ *id: field$/d' "$tmp/splash/ui/Splash.qml"
if ( MONARCHY_SPLASH="$tmp/splash" monarchy_build_greeter "$tmp/stale" ) >/dev/null 2>&1; then
    fail "built a greeter from a Splash.qml it no longer fits"
fi

echo "greetd: passed"
