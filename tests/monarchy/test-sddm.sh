#!/usr/bin/env bash
# The way the greeter strands someone. No sudo, no systemctl.
#
# A stock Hyprland session marked Hidden=true instead of NoDisplay=true.
# `uwsm start … hyprland.desktop` refuses a Hidden entry, so the session the
# greeter launches exits immediately and there is no way forward.
#
# Everything else about the greeter -- which drop-in wins, what colour the
# background is, whose logo is on it -- is cosmetic. A breeze greeter is ugly
# and still lets you in. See CODING_STANDARDS.md.
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../helpers.sh
source "$TEST_DIR/../helpers.sh"
# shellcheck source=../../lib/monarchy/common.sh
source "$LIB/common.sh"
# shellcheck source=../../lib/monarchy/users.sh
source "$LIB/users.sh"
# shellcheck source=../../lib/monarchy/sessions.sh
source "$LIB/sessions.sh"
# shellcheck source=../../lib/monarchy/sddm.sh
source "$LIB/sddm.sh"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export MONARCHY_LOG=$tmp/log

# --- hiding the stock Hyprland sessions ----------------------------------

sess=$tmp/wayland-sessions
mkdir -p "$sess"
write_session() {
    cat >"$sess/$1.desktop" <<EOF
[Desktop Entry]
Name=$1
Exec=$2
DesktopNames=Hyprland
EOF
}
write_session hyprland /usr/bin/start-hyprland
write_session hyprland-uwsm 'uwsm start -e -D Hyprland hyprland.desktop'
write_session omarchy 'uwsm start -g -1 -e -D Hyprland hyprland.desktop'
write_session plasma /usr/bin/startplasma-wayland
export MONARCHY_WAYLAND_SESSIONS_DIR=$sess

# The whole visibility state of the directory, as one value. Asserting on
# this rather than on "Hidden is not present" means a third key with the same
# effect would show up here too, and a rename of the function under test
# cannot leave the assertion passing for nothing.
visibility() {
    local f
    for f in "$sess"/*.desktop; do
        printf '%s:%s\n' "$(basename "$f" .desktop)" \
            "$(grep -E '^(NoDisplay|Hidden)=' "$f" | paste -sd, - || true)"
    done | LC_ALL=C sort
}

before_omarchy=$(cat "$sess/omarchy.desktop")
before_plasma=$(cat "$sess/plasma.desktop")

monarchy_hide_stock_hyprland_sessions
want='hyprland-uwsm:NoDisplay=true
hyprland:NoDisplay=true
omarchy:
plasma:'
[ "$(visibility)" = "$want" ] || fail "visibility after hiding is:
$(visibility)"

# The two sessions a person actually picks must come out byte-identical.
[ "$(cat "$sess/omarchy.desktop")" = "$before_omarchy" ] \
    || fail "hiding rewrote omarchy.desktop"
[ "$(cat "$sess/plasma.desktop")" = "$before_plasma" ] \
    || fail "hiding rewrote plasma.desktop"

# An apply runs on every update, so twice has to equal once.
monarchy_hide_stock_hyprland_sessions
[ "$(visibility)" = "$want" ] || fail "hiding is not idempotent:
$(visibility)"
monarchy_check_hidden_hyprland_sessions

# Hidden=true is the brick: uwsm refuses the entry the greeter would launch.
# Refusing to proceed is the only safe answer, so the function must exit
# non-zero rather than carry on.
printf '\nHidden=true\n' >>"$sess/hyprland.desktop"
if ( monarchy_hide_stock_hyprland_sessions ) 2>/dev/null; then
    fail "hiding accepted a Hidden=true hyprland.desktop"
fi
unset MONARCHY_WAYLAND_SESSIONS_DIR

echo "sddm tests passed"
