#!/bin/bash
# Installed to /usr/local/lib/monarchy/steam-records by lib/games.sh and run
# as each player by the monarchy-steam-records user unit: once at login,
# before anything starts Steam, and again whenever their steamapps changes.
#
# steamapps/common is shared, but the install record for each game and tool
# (appmanifest_<id>.acf) stays in each player's own steamapps. A player whose
# Steam has no record for something already in common treats it as missing
# and rewrites it, and that rewrite of a shared tool (Proton, Steam Linux
# Runtime) is what breaks the other players' launches. Homes are mode 700, so
# records travel through /games/steam/records:
#
#   publish  every record of this player's that is fully installed and whose
#            folder is in common goes there, unless a newer build is there.
#   pull     with this player's Steam closed, every record there whose folder
#            is in common replaces this player's own when theirs is missing,
#            at an older build, or not fully installed at the same build.
#
# Newest build wins in both directions. A record for a game the player keeps
# in another library is never pulled, so Steam never sees it twice.

set -u

records=${STEAM_RECORDS_DIR:-/games/steam/records}
common=${STEAM_RECORDS_COMMON:-/games/steam/common}
steam=${STEAM_RECORDS_STEAM:-$HOME/.local/share/Steam}
steamapps=$steam/steamapps

[ -d "$records" ] && [ -w "$records" ] || exit 0
[ -d "$steamapps" ] || exit 0

field() {
    sed -n "s/^[[:space:]]*\"$1\"[[:space:]]*\"\(.*\)\"/\1/p" "$2" | head -n 1
}

installed() {
    [ "$(field StateFlags "$1")" = 4 ]
}

build() {
    local b
    b=$(field buildid "$1")
    case "$b" in '' | *[!0-9]*) b=0 ;; esac
    printf '%s\n' "$b"
}

in_common() {
    local dir
    dir=$(field installdir "$1")
    [ -n "$dir" ] && [ -d "$common/$dir" ] \
        && [ -n "$(find "$common/$dir" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]
}

# Atomic, so a Steam reading the directory never sees half a record.
place() {
    local src=$1 dest=$2 tmp
    tmp=$(mktemp "${dest%/*}/.steam-records.XXXXXX") || return 1
    if cat "$src" >"$tmp" && chmod 664 "$tmp" && mv -f "$tmp" "$dest"; then
        return 0
    fi
    rm -f "$tmp"
    return 1
}

other_library_has() {
    local name=$1 vdf=$steamapps/libraryfolders.vdf path
    [ -f "$vdf" ] || return 1
    while read -r path; do
        [ "$path" = "$steam" ] && continue
        [ -f "$path/steamapps/$name" ] && return 0
    done < <(sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)"/\1/p' "$vdf")
    return 1
}

publish() {
    local own name shared
    for own in "$steamapps"/appmanifest_*.acf; do
        [ -f "$own" ] || continue
        { installed "$own" && in_common "$own"; } || continue
        name=${own##*/}
        shared=$records/$name
        if [ -f "$shared" ] && [ "$(build "$shared")" -ge "$(build "$own")" ]; then
            continue
        fi
        place "$own" "$shared" && echo "published $name (build $(build "$own"))"
    done
}

pull() {
    local shared name own
    if pgrep -u "$(id -u)" -x steam >/dev/null; then
        echo "Steam is running; pulling waits for the next login or change"
        return 0
    fi
    for shared in "$records"/appmanifest_*.acf; do
        [ -f "$shared" ] || continue
        in_common "$shared" || continue
        name=${shared##*/}
        own=$steamapps/$name
        if [ -f "$own" ]; then
            if installed "$own"; then
                [ "$(build "$shared")" -gt "$(build "$own")" ] || continue
            else
                [ "$(build "$shared")" -ge "$(build "$own")" ] || continue
            fi
        fi
        other_library_has "$name" && continue
        place "$shared" "$own" && echo "pulled $name (build $(build "$shared"))"
    done
}

publish
pull
