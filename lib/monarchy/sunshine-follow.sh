#!/usr/bin/env bash
# Installed to /usr/local/lib/monarchy/sunshine-follow by lib/monarchy/greetd.sh.
# A login screen or a text login on screen changes nothing: neither can be
# streamed, so stopping the last person's Sunshine for one gains nobody anything.
set -uo pipefail

UNIT=${MONARCHY_SUNSHINE_UNIT:-app-dev.lizardbyte.app.Sunshine.service}
POLL=${MONARCHY_SUNSHINE_POLL:-3}

desktop_on_screen() {
    local id key value user="" class="" type=""
    id=$(loginctl show-seat seat0 -p ActiveSession --value 2>/dev/null)
    [ -n "$id" ] || return 0
    while IFS='=' read -r key value; do
        case "$key" in
            User) user=$value ;;
            Class) class=$value ;;
            Type) type=$value ;;
        esac
    done < <(loginctl show-session "$id" -p User -p Class -p Type 2>/dev/null)
    if [ "$class" = user ] && [ "$type" = wayland ]; then
        printf '%s\n' "$user"
    fi
}

# Sunshine binds its video port for a stream and closes it when the last
# client has gone.
streaming() {
    [ -n "$(ss -Huln 'sport = :47998')" ]
}

running() {
    [ -n "$(ss -Htln 'sport = :48010')" ]
}

# Nothing announces the end of a stream or a freed port, so those two are
# polled, and only while somebody is waiting on them.
follow() {
    local uid
    while uid=$(desktop_on_screen) && [ -n "$uid" ]; do
        if [ "$uid" != "$UID" ]; then
            systemctl --user is-active --quiet "$UNIT" || return 0
            if ! streaming; then
                systemctl --user stop "$UNIT"
                return 0
            fi
        else
            systemctl --user is-active --quiet "$UNIT" && return 0
            systemctl --user is-enabled --quiet "$UNIT" || return 0
            if ! running; then
                # Switching back and forth would otherwise use up the unit's
                # start limit.
                systemctl --user reset-failed "$UNIT" 2>/dev/null
                systemctl --user start --no-block "$UNIT"
                return 0
            fi
        fi
        sleep "$POLL"
    done
}

if [ "${1:-}" = --may-run ]; then
    uid=$(desktop_on_screen)
    { [ -z "$uid" ] || [ "$uid" = "$UID" ]; } && ! running
    exit
fi

# gdbus prints two lines once it is listening, so the first pass cannot miss a
# switch made while it starts.
gdbus monitor --system --dest org.freedesktop.login1 \
    --object-path /org/freedesktop/login1/seat/seat0 |
    while IFS= read -r _; do
        follow
    done
