#!/bin/bash
# Installed to /usr/local/lib/monarchy/steam-watch by lib/games.sh and run as
# each player by the monarchy-steam-watch user unit for as long as their
# desktop session lasts.
#
# Follows the player's own Steam logs for the failures a shared library
# causes: an update or a launch stopped by a file it was not allowed to
# write or change, or a shared tool left half-installed. The first one in a while
# raises a notification; a click hands the lines to the default coding agent
# (steam-agent). The method it follows is /usr/local/share/monarchy/
# steam-library.md.
#
# Pressure-vessel's "W: Cannot chmod" warnings are left out: it prints them
# for every launch in a shared runtime, and they do not stop a game.

set -uo pipefail

logs=$HOME/.local/share/Steam/logs
state=${XDG_STATE_HOME:-$HOME/.local/state}/monarchy
issues=$state/steam-issues.log
agent=/usr/local/lib/monarchy/steam-agent
quiet_seconds=${MONARCHY_STEAM_WATCH_QUIET:-900}

[[ " $(id -nG) " == *" games "* ]] || exit 0
mkdir -p "$logs" "$state"

problem='PermissionError|Operation not permitted|Permission denied|File locked|Disk write failure|File commit failed|update canceled'
missing='SteamLinuxRuntime[^ ]*/[^ ]*: No such file or directory|Proton[^/]*/proton.*No such file or directory'
noise='pressure-vessel-wrap\[[0-9]+\]: W: |Fossilize|update canceled : Disabled \(Suspended\)'

last=0
tail -n0 -F -q "$logs/content_log.txt" "$logs/console-linux.txt" "$logs/compat_log.txt" 2>/dev/null |
    while IFS= read -r line; do
        [[ $line =~ $noise ]] && continue
        if [[ $line =~ $problem ]]; then
            [[ $line == *steamapps/common* || $line == *"/games/"* || $line == *"AppID "* ]] || continue
        elif ! [[ $line =~ $missing ]]; then
            continue
        fi

        printf '%s\n' "$line" >>"$issues"
        tail -n 200 "$issues" >"$issues.tmp" && mv -f "$issues.tmp" "$issues"

        now=$EPOCHSECONDS
        ((now - last < quiet_seconds)) && continue
        omarchy-notification-wait 2>/dev/null || continue
        # --exec rather than a libnotify action: the Omarchy shell runs clicks
        # from its own hint. It consumes the rest of the line, so it is last.
        omarchy-notification-send \
            --urgency critical \
            -g "$(printf '\U000f04d3')" \
            "Steam hit a problem with the shared games" \
            "Restarting Steam usually fixes it. Click to have the agent look." \
            --exec "$agent" "$issues" && last=$now
    done
