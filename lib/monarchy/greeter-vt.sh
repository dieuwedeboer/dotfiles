#!/usr/bin/env bash
# Put a greeter back on the greeter's VT when somebody switches to it and
# finds it empty. SDDM starts one greeter, stops it once somebody logs in, and
# only starts another when asked (Seat.SwitchToGreeter). Ctrl+Alt+F1 is a
# plain VT switch that never asks, so after the first login it lands on a
# black VT that ignores input.
#
# It only acts on arriving at the VT, never while sitting on it, so a greeter
# that fails to start is not retried in a loop and nobody is pulled out of a
# session.
set -euo pipefail

DM=org.freedesktop.DisplayManager
SEAT_PATH=/org/freedesktop/DisplayManager/Seat0
SEAT_IFACE=org.freedesktop.DisplayManager.Seat
# SDDM puts every greeter on MinimumVT, which is 1 unless sddm.conf says
# otherwise. The VT cannot be read off a greeter session when there is none.
GREETER_TTY=tty${MONARCHY_GREETER_VT:-1}
ACTIVE=${MONARCHY_ACTIVE_VT_FILE:-/sys/class/tty/tty0/active}
POLL=${MONARCHY_GREETER_VT_POLL:-0.5}
# SwitchToGreeter jumps to the VT a moment after logind has the greeter
# session, and so does SDDM at boot. Waiting this long before checking keeps
# the watcher from asking for a second greeter while the first is arriving.
SETTLE=${MONARCHY_GREETER_VT_SETTLE:-1.5}

greeter_present() {
    local id class state
    while read -r id _; do
        [ -n "$id" ] || continue
        class=$(loginctl show-session "$id" -p Class --value 2>/dev/null || true)
        [ "$class" = greeter ] || continue
        state=$(loginctl show-session "$id" -p State --value 2>/dev/null || true)
        [ "$state" = closing ] && continue
        return 0
    done < <(loginctl list-sessions --no-legend 2>/dev/null)
    return 1
}

active_tty() {
    local vt=""
    read -r vt <"$ACTIVE" || true
    printf '%s\n' "$vt"
}

prev=$(active_tty)
while :; do
    sleep "$POLL"
    cur=$(active_tty)
    if [ "$cur" = "$prev" ]; then
        continue
    fi
    prev=$cur
    [ "$cur" = "$GREETER_TTY" ] || continue
    sleep "$SETTLE"
    [ "$(active_tty)" = "$GREETER_TTY" ] || continue
    greeter_present && continue
    echo "no greeter on $GREETER_TTY; asking SDDM for one"
    busctl --system call "$DM" "$SEAT_PATH" "$SEAT_IFACE" SwitchToGreeter \
        || echo "SwitchToGreeter failed" >&2
done
