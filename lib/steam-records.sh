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
#
# Each drive in /etc/monarchy/steam-drives has a common and records of its own
# (ADR 0021), and all of this happens per library, for the libraries this
# player's Steam has. When someone moves a game to another drive:
#
#   follow   with this player's Steam closed, their record and their Proton
#            prefix, which holds the saves, move to the library the game is in
#            now. Otherwise their Steam would download it again where it was.
#
# Steam leaves a stub folder behind when it moves a game, such as a shader
# cache the game wrote, so a folder that merely exists is not a game: before a
# record is placed anywhere the folder has to hold half its recorded size.

set -u

base_records=${STEAM_RECORDS_DIR:-/games/steam/records}
base_common=${STEAM_RECORDS_COMMON:-/games/steam/common}
steam=${STEAM_RECORDS_STEAM:-$HOME/.local/share/Steam}
drives=${STEAM_RECORDS_DRIVES:-/etc/monarchy/steam-drives}
vdf=$steam/steamapps/libraryfolders.vdf

library_paths() {
    [ -f "$vdf" ] || return 0
    sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)"/\1/p' "$vdf"
}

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

present() {
    local size have
    in_common "$1" || return 1
    size=$(field SizeOnDisk "$1")
    case "$size" in '' | *[!0-9]*) return 0 ;; esac
    have=$(du -sb "$common/$(field installdir "$1")" 2>/dev/null | cut -f1)
    [ "${have:-0}" -ge $((size / 2)) ]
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
    local name=$1 path
    while read -r path; do
        [ "$path" = "${steamapps%/steamapps}" ] && continue
        [ -f "$path/steamapps/$name" ] && return 0
    done < <(library_paths)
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
        present "$own" || continue
        place "$own" "$shared" && echo "published $name (build $(build "$own"))"
    done
}

pull() {
    local shared name own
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
        present "$shared" || continue
        place "$shared" "$own" && echo "pulled $name (build $(build "$shared"))"
    done
}

use() {
    steamapps=${libraries[$1]}
    common=${commons[$1]}
    records=${shares[$1]}
}

follow() {
    local from=$1 own name id to stale
    use "$from"
    for own in "$steamapps"/appmanifest_*.acf; do
        [ -f "$own" ] || continue
        name=${own##*/}
        id=${name#appmanifest_}
        id=${id%.acf}
        stale=$steamapps/compatdata/$id
        for to in "${!libraries[@]}"; do
            [ "$to" != "$from" ] && [ -f "${shares[$to]}/$name" ] || continue
            use "$from"
            present "$own" && break
            use "$to"
            [ ! -f "$steamapps/$name" ] || continue
            present "$records/$name" || continue
            # Steam makes an empty prefix folder for games that need none.
            rmdir "$steamapps/compatdata/$id" 2>/dev/null
            if [ -d "$stale" ]; then
                if [ -e "$steamapps/compatdata/$id" ]; then
                    echo "$name moved to $common; a prefix is already there, so $stale stays"
                elif ! mv -T "$stale" "$steamapps/compatdata/$id"; then
                    echo "could not move $stale; $name stays where it was" >&2
                    break
                fi
            fi
            place "$records/$name" "$steamapps/$name" && rm -f "$own" \
                && echo "followed $name to $common"
            break
        done
        use "$from"
    done
}

libraries=() commons=() shares=()
add() {
    [ -d "$1" ] && [ -d "$3" ] && [ -w "$3" ] || return 0
    libraries+=("$1") commons+=("$2") shares+=("$3")
}

add "$steam/steamapps" "$base_common" "$base_records"
if [ -f "$drives" ]; then
    while read -r drive; do
        library=$drive/steam/players/$(id -un)
        library_paths | grep -qxF "$library" || continue
        add "$library/steamapps" "$drive/steam/common" "$drive/steam/records"
    done < <(sed -n 's|^[[:space:]]*\(/[^[:space:]]*[^[:space:]/]\)/*[[:space:]]*$|\1|p' "$drives")
fi

for i in "${!libraries[@]}"; do
    use "$i"
    publish
done
if pgrep -u "$(id -u)" -x steam >/dev/null; then
    echo "Steam is running; pulling waits for the next login or change"
    exit 0
fi
for i in "${!libraries[@]}"; do
    follow "$i"
done
for i in "${!libraries[@]}"; do
    use "$i"
    pull
done
