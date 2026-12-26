# shellcheck shell=bash
# The shared game library. Sourced by household.sh; lib/monarchy.sh is in
# scope, so monarchy_human_accounts and the ledger are too.
#
# <pool>/games, mounted at /games, holds game files that every player shares
# and that no snapshot ever keeps. A game update rewrites tens of gigabytes,
# and every snapshot that still holds the old files keeps them on disk. The
# dataset sits beside ROOT, so the pre-update hook's recursive snapshot of
# ROOT/cos cannot reach it, and sanoid.conf does not list it. See ADR 0006.
#
# Steam's steamapps/common is shared: /games/steam/common is bind-mounted over
# each player's ~/.local/share/Steam/steamapps/common. Each player's
# steamapps/downloading is a relative link to common/.downloading/<user>, so
# it resolves through that same bind mount. Install records, temp files, shader caches and
# Proton prefixes stay in each player's own home, so every Steam client keeps
# its own state and Wine's prefix ownership check never meets another player's
# prefix. Install records are copied between players through
# /games/steam/records; see games_ensure_records. The shader cache is shared
# too, through a link like downloading's; see games_ensure_shadercache.
# /games is laid out so more of steamapps, or another launcher, can move in
# later.
#
# Every human account on the box is a player. They share the games
# group, and /games is setgid with a default ACL. Steam creates files with
# its own modes, which override the ACL, so a root timer gives group write
# back, and each player's Steam updates games in its own hours; see
# games_ensure_sharing and ADR 0016.
#
# Other drives can hold more of the library: each mount point listed in
# /etc/monarchy/steam-drives gets a shared common of its own and a Steam
# library per player. See games_ensure_drives and ADR 0021.

GAMES_GROUP=games
GAMES_ROOT=/games
GAMES_STEAM_COMMON=$GAMES_ROOT/steam/common
GAMES_STEAM_DOWNLOADING=$GAMES_STEAM_COMMON/.downloading
GAMES_STEAM_OLD_DOWNLOADING=$GAMES_ROOT/steam/downloading
GAMES_STEAM_SHADERCACHE=$GAMES_STEAM_COMMON/.shadercache
GAMES_STEAM_RECORDS=$GAMES_ROOT/steam/records
GAMES_RECORDS_BIN=${GAMES_RECORDS_BIN:-/usr/local/lib/monarchy/steam-records}
GAMES_USER_UNIT_DIR=${GAMES_USER_UNIT_DIR:-/etc/systemd/user}
GAMES_RECORDS_UNIT=monarchy-steam-records
GAMES_UNIT_DIR=${GAMES_UNIT_DIR:-/etc/systemd/system}
GAMES_FIXUPS_BIN=${GAMES_FIXUPS_BIN:-/usr/local/lib/monarchy/proton-fixups}
GAMES_FIXUPS_UNIT=monarchy-proton-fixups
GAMES_UNIT_MARK="# monarchy: shared Steam game files"
GAMES_GROUPWRITE_BIN=${GAMES_GROUPWRITE_BIN:-/usr/local/lib/monarchy/steam-groupwrite}
GAMES_GROUPWRITE_UNIT=monarchy-steam-groupwrite
GAMES_WINDOW_BIN=${GAMES_WINDOW_BIN:-/usr/local/lib/monarchy/steam-window}
GAMES_WINDOW_UNIT=monarchy-steam-window
GAMES_WINDOWS_FILE=${GAMES_WINDOWS_FILE:-/etc/monarchy/steam-update-windows}
GAMES_WATCH_BIN=${GAMES_WATCH_BIN:-/usr/local/lib/monarchy/steam-watch}
GAMES_WATCH_UNIT=monarchy-steam-watch
GAMES_AGENT_BIN=${GAMES_AGENT_BIN:-/usr/local/lib/monarchy/steam-agent}
GAMES_GUIDE=${GAMES_GUIDE:-/usr/local/share/monarchy/steam-library.md}
GAMES_DRIVES_FILE=${GAMES_DRIVES_FILE:-/etc/monarchy/steam-drives}
GAMES_LIBRARIES_BIN=${GAMES_LIBRARIES_BIN:-/usr/local/lib/monarchy/steam-libraries}
GAMES_LIBRARIES_UNIT=monarchy-steam-libraries
GAMES_PORT_GENERATOR=${GAMES_PORT_GENERATOR:-/etc/systemd/user-environment-generators/60-monarchy-steam-port}

games_dataset() {
    printf '%s/games\n' "${MONARCHY_ROOT_DATASET%%/*}"
}

games_ensure_dataset() {
    local dataset pool prop snap
    dataset=$(games_dataset)
    pool=${dataset%%/*}
    if ! command -v zfs >/dev/null 2>&1 || ! zfs list -H -o name "$pool" >/dev/null 2>&1; then
        monarchy_skipped "no pool $pool; shared game library"
        return 2
    fi
    if ! zfs list -H -o name "$dataset" >/dev/null 2>&1; then
        monarchy_sudo zfs create \
            -o mountpoint="$GAMES_ROOT" \
            -o recordsize=1M \
            -o atime=off \
            -o acltype=posix \
            -o xattr=sa \
            -o com.sun:auto-snapshot=false \
            "$dataset"
        monarchy_changed "created $dataset at $GAMES_ROOT"
    fi
    for prop in mountpoint="$GAMES_ROOT" recordsize=1M atime=off acltype=posix xattr=sa com.sun:auto-snapshot=false; do
        if [ "$(zfs get -H -o value "${prop%%=*}" "$dataset")" != "${prop#*=}" ]; then
            monarchy_sudo zfs set "$prop" "$dataset"
            monarchy_changed "set $prop on $dataset"
        fi
    done
    # A recursive snapshot of the whole pool is the one way left to catch it.
    while read -r snap; do
        monarchy_sudo zfs destroy "$snap"
        monarchy_changed "destroyed $snap; games are never snapshotted"
    done < <(zfs list -H -o name -t snapshot -d 1 "$dataset")
}

# Group-owned, group-writable, setgid directories with a default ACL. Steam
# creates files with its own modes, which override the ACL, and games copied
# in by hand can drop out of it too; the steam-groupwrite timer keeps
# common right between applies.
# Only the paths that are wrong get touched, so a correct tree costs one walk.
games_ensure_layout() {
    local dir
    for dir in "$GAMES_ROOT" "$GAMES_ROOT/steam" "$GAMES_STEAM_COMMON" "$GAMES_STEAM_RECORDS"; do
        [ -d "$dir" ] || monarchy_sudo mkdir "$dir"
    done
    games_share_tree "$GAMES_ROOT"
}

games_share_tree() {
    local root=$1 wrong
    wrong=$(monarchy_sudo find "$root" -xdev ! -type l \
        \( ! -group "$GAMES_GROUP" -o ! -perm -0060 -o \( -type d ! -perm -2070 \) \) \
        -print | wc -l)
    [ "$wrong" -gt 0 ] || return 0
    monarchy_sudo find "$root" -xdev ! -type l ! -group "$GAMES_GROUP" \
        -exec chgrp "$GAMES_GROUP" {} +
    monarchy_sudo find "$root" -xdev ! -type l ! -perm -0060 \
        -exec chmod g+rwX {} +
    monarchy_sudo find "$root" -xdev -type d ! -perm -2070 \
        -exec chmod g+sx {} + \
        -exec setfacl -d -m u::rwx,g::rwx,o::rx {} +
    monarchy_changed "gave the $GAMES_GROUP group write access to $wrong path(s) under $root"
}

# Every human account: the shared library is for anyone who sits down at the
# box.
games_players() {
    monarchy_human_accounts
}

# Membership is exactly the players: an account that is deleted leaves it.
games_ensure_group() {
    local user member want=" $* "
    for user in "$@"; do
        if ! id -nG "$user" | tr ' ' '\n' | grep -qx "$GAMES_GROUP"; then
            monarchy_sudo gpasswd -a "$user" "$GAMES_GROUP" >/dev/null
            monarchy_changed "added $user to $GAMES_GROUP; it takes effect at their next login"
        fi
    done
    for member in $(getent group "$GAMES_GROUP" | cut -d: -f4 | tr , ' '); do
        case "$want" in
            *" $member "*) ;;
            *)
                monarchy_sudo gpasswd -d "$member" "$GAMES_GROUP" >/dev/null
                monarchy_changed "removed $member from $GAMES_GROUP: not a human account on this box"
                ;;
        esac
    done
}

# With a drive, the unit waits for it. A dead or unplugged drive must not
# hold up the boot, so such a mount is nofail, which keeps it from being
# ordered before local-fs.target, and nothing at boot requires it.
games_mount_unit() {
    local requires="Requires=zfs-mount.service
After=zfs-mount.service" options=bind target=local-fs.target
    if [ -n "${4:-}" ]; then
        requires="RequiresMountsFor=$4"
        options=bind,nofail
        target=multi-user.target
    fi
    cat <<EOF
$GAMES_UNIT_MARK
[Unit]
Description=$1
$requires

[Mount]
What=$2
Where=$3
Type=none
Options=$options

[Install]
WantedBy=$target
EOF
}

# systemd refuses a Where= that contains a symlink ("Mount path … is not
# canonical"). Following the link and mounting the target would hide an
# existing library under an empty /games tree. Same decision as a directory
# that already holds files: skip the mount, and leave the link for the player
# to retire after they have moved the files.
games_path_has_symlink() {
    local path=$1
    # Homes are mode 700. A walk as the admin cannot see another player's
    # symlink, systemd then refuses the mount, and that refusal used to stop
    # the install before Monarchy apply.
    # $1 and $path are for the root shell. They must not expand here.
    # shellcheck disable=SC2016
    monarchy_sudo bash -c '
        path=$1
        while [ "$path" != / ] && [ -n "$path" ]; do
            [ -L "$path" ] && exit 0
            path=$(dirname "$path")
        done
        exit 1
    ' _ "$path"
}

# One bind mount of what over where, added to games_wanted. A bind mount, not
# a symlink: Steam and its runtime container see an ordinary directory. A
# where that already holds files is never mounted over, because the hidden
# files would still take their space in /home.
games_ensure_mount() {
    local user=$1 description=$2 what=$3 where=$4 drive=${5:-} unit
    if games_path_has_symlink "$where"; then
        monarchy_skipped "$where contains a symlink; not mounted. Move its contents into $what, replace the symlink with a directory, then re-run (README: Shared game library)"
        return 0
    fi
    unit=$(systemd-escape --path --suffix=mount "$where")
    if ! monarchy_sudo mountpoint -q "$where" \
        && [ -n "$(monarchy_sudo find "$where" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]; then
        monarchy_skipped "$where is not empty; not mounted. Move its contents into $what with Steam closed, then re-run (README: Shared game library)"
        return 0
    fi
    games_wanted+=("$unit")
    monarchy_sudo runuser -u "$user" -- mkdir -p "$where"
    if ! games_mount_unit "$description" "$what" "$where" "$drive" | monarchy_sudo cmp -s - "$GAMES_UNIT_DIR/$unit"; then
        games_mount_unit "$description" "$what" "$where" "$drive" | monarchy_sudo tee "$GAMES_UNIT_DIR/$unit" >/dev/null
        games_reload=1
        monarchy_changed "wrote $unit"
    fi
}

# downloading is Steam's staging for installs and updates, kept off /home so
# no snapshot holds a half-finished download. Each player gets their own,
# because two clients staging the same game in one directory would clash.
#
# It has to sit inside the common bind mount. Steam finishes an install by
# renaming each file from downloading into common, and the kernel refuses a
# rename between two mounts even on one filesystem. Steam then falls back to
# a copy, which fails on a symlink to a directory ("File locked"), and Proton
# ships those. The link is relative because an absolute /games path would
# reach the same files through the /games mount, not the bind mount.
#
# A player who still has the old separate downloading mount is moved over
# with their Steam closed: the mount is retired and any staged download moves
# across, which is a rename on the same dataset.
games_ensure_downloading() {
    local user=$1 steamapps=$2 downloads=$GAMES_STEAM_DOWNLOADING/$1 old=$GAMES_STEAM_OLD_DOWNLOADING/$1 where unit
    where=$steamapps/downloading
    unit=$(systemd-escape --path --suffix=mount "$where")
    if [ "$(monarchy_sudo readlink "$where" 2>/dev/null)" = "common/.downloading/$user" ] && [ ! -e "$old" ]; then
        return 0
    fi
    if pgrep -u "$user" -x steam >/dev/null; then
        monarchy_sudo mountpoint -q "$where" && games_wanted+=("$unit")
        monarchy_skipped "$user's Steam is running; their downloads move into common at the next apply"
        return 0
    fi
    if [ ! -d "$downloads" ]; then
        [ -d "$GAMES_STEAM_DOWNLOADING" ] || monarchy_sudo install -d -g "$GAMES_GROUP" -m 2775 "$GAMES_STEAM_DOWNLOADING"
        monarchy_sudo install -d -o "$user" -g "$GAMES_GROUP" -m 2775 "$downloads"
        monarchy_sudo setfacl -d -m u::rwx,g::rwx,o::rx "$GAMES_STEAM_DOWNLOADING" "$downloads"
        monarchy_changed "created $downloads"
    fi
    if [ -f "$GAMES_UNIT_DIR/$unit" ]; then
        monarchy_sudo systemctl disable --now "$unit" 2>/dev/null || true
        monarchy_sudo rm -f "$GAMES_UNIT_DIR/$unit"
        games_reload=1
        monarchy_changed "retired $unit; downloads now sit inside the common mount"
    fi
    if monarchy_sudo mountpoint -q "$where"; then
        monarchy_skipped "$where is still mounted; not linked"
        return 1
    fi
    if [ -d "$old" ]; then
        if [ -n "$(monarchy_sudo find "$downloads" -mindepth 1 -maxdepth 1 -print -quit)" ]; then
            monarchy_skipped "$old and $downloads both hold files; move one into the other by hand, then re-run"
            return 0
        fi
        monarchy_sudo find "$old" -mindepth 1 -maxdepth 1 -exec mv -t "$downloads" {} +
        monarchy_sudo rmdir "$old"
        monarchy_changed "moved $user's staged downloads into $downloads"
    fi
    # Homes are mode 700: only root sees what is at $where.
    if monarchy_sudo test -L "$where"; then
        monarchy_sudo rm -f "$where"
    elif monarchy_sudo test -d "$where"; then
        # Left by a run before 22 December 2026 that linked into this folder
        # rather than replacing it: the folder's only entry is that link.
        if [ "$(monarchy_sudo readlink "$where/$user" 2>/dev/null)" = "common/.downloading/$user" ] \
            && [ "$(monarchy_sudo find "$where" -mindepth 1 -maxdepth 1 | wc -l)" = 1 ]; then
            monarchy_sudo rm -f "$where/$user"
        fi
        if ! monarchy_sudo rmdir "$where" 2>/dev/null; then
            monarchy_skipped "$where is not empty; not linked. Move its contents into $downloads with Steam closed, then re-run"
            return 0
        fi
    fi
    monarchy_sudo runuser -u "$user" -- ln -sT "common/.downloading/$user" "$where"
    monarchy_changed "linked $where into the common mount"
}

# One shader cache for every player: they share a GPU, the cache is
# rebuilt on demand, and in a home it would sit in every snapshot. Steam
# commits downloaded shaders with a rename from downloading, so it lives in
# the common mount for the same reason downloading does.
#
# Whatever the player's shadercache is now, a folder or a link to one
# somewhere else, its per-game caches move in with their Steam closed. A
# game whose cache is already shared keeps the shared one, and the leftover
# stays where it was for the admin to delete.
games_ensure_shadercache() {
    local user=$1 steamapps=$2 where src entry kept=0 moved=0
    where=$steamapps/shadercache
    [ "$(monarchy_sudo readlink "$where" 2>/dev/null)" = common/.shadercache ] && return 0
    if pgrep -u "$user" -x steam >/dev/null; then
        monarchy_skipped "$user's Steam is running; their shader cache moves into common at the next apply"
        return 0
    fi
    if [ ! -d "$GAMES_STEAM_SHADERCACHE" ]; then
        monarchy_sudo install -d -g "$GAMES_GROUP" -m 2775 "$GAMES_STEAM_SHADERCACHE"
        monarchy_sudo setfacl -d -m u::rwx,g::rwx,o::rx "$GAMES_STEAM_SHADERCACHE"
        monarchy_changed "created $GAMES_STEAM_SHADERCACHE"
    fi
    src=$(monarchy_sudo readlink -f "$where" 2>/dev/null) || src=
    if [ -n "$src" ] && monarchy_sudo test -d "$src"; then
        while IFS= read -r -d '' entry; do
            if monarchy_sudo test -e "$GAMES_STEAM_SHADERCACHE/${entry##*/}"; then
                kept=$((kept + 1))
            else
                monarchy_sudo mv "$entry" "$GAMES_STEAM_SHADERCACHE/" \
                    && monarchy_sudo chgrp -hR "$GAMES_GROUP" "$GAMES_STEAM_SHADERCACHE/${entry##*/}" \
                    && moved=$((moved + 1))
            fi
        done < <(monarchy_sudo find "$src" -mindepth 1 -maxdepth 1 -print0)
        [ "$moved" -eq 0 ] || monarchy_changed "moved $moved game shader cache(s) from $src into $GAMES_STEAM_SHADERCACHE"
    fi
    if monarchy_sudo test -L "$where"; then
        monarchy_sudo rm -f "$where"
    elif monarchy_sudo test -d "$where" && ! monarchy_sudo rmdir "$where" 2>/dev/null; then
        monarchy_skipped "$where still holds $kept game shader cache(s) already shared; delete it with Steam closed, then re-run"
        return 0
    fi
    [ "$kept" -eq 0 ] || [ "$src" = "$where" ] \
        || monarchy_skipped "$src still holds $kept game shader cache(s) already shared; delete it when no link points there"
    monarchy_sudo runuser -u "$user" -- ln -s common/.shadercache "$where"
    monarchy_changed "linked $where into the common mount"
}

# The mount points of the extra drives, one per line. Which drives a box has
# is a fact about the box, so the file is written by hand and never by apply.
games_drives() {
    [ -f "$GAMES_DRIVES_FILE" ] || return 0
    sed -n 's|^[[:space:]]*\(/[^[:space:]]*[^[:space:]/]\)/*[[:space:]]*$|\1|p' "$GAMES_DRIVES_FILE"
}

# steamapps/<name> as a link, replacing only an empty folder.
games_ensure_link() {
    local user=$1 where=$2 target=$3
    [ "$(monarchy_sudo readlink "$where" 2>/dev/null)" = "$target" ] && return 0
    if monarchy_sudo test -L "$where" \
        || { monarchy_sudo test -e "$where" && ! monarchy_sudo rmdir "$where" 2>/dev/null; }; then
        monarchy_skipped "$where is in the way of a link to $target; move it with Steam closed, then re-run"
        return 0
    fi
    monarchy_sudo runuser -u "$user" -- ln -sT "$target" "$where"
    monarchy_changed "linked $where to $target"
}

# <drive>/steam holds what /games/steam does, common and records, plus one
# Steam library per player under players/<user>. The library sits on the
# drive so Steam reads the drive's free space, and only its common is shared.
#
# Proton prefixes hold saves, so they stay in the player's home, where they
# are encrypted and snapshotted. Each drive has its own folder there: Steam
# moves a game's prefix along with the game, and with one folder behind two
# libraries it would copy the prefix onto itself and then delete it.
games_ensure_drive() {
    local drive=$1 user home library steamapps prefixes dir
    shift
    local root=$drive/steam
    # Passing through is enough: what else is on the drive stays unlisted.
    if [ -z "$(monarchy_sudo find "$drive" -maxdepth 0 -perm -0001)" ] \
        && ! monarchy_sudo getfacl -cp "$drive" | grep -q "^group:$GAMES_GROUP:..x"; then
        monarchy_sudo setfacl -m "g:$GAMES_GROUP:--x" "$drive" || return 0
        monarchy_changed "let the $GAMES_GROUP group pass through $drive"
    fi
    for dir in "$root" "$root/players"; do
        [ -d "$dir" ] || monarchy_sudo install -d -o root -g root -m 755 "$dir"
    done
    if ! monarchy_sudo setfacl -d -m u::rwx,g::rwx,o::rx "$root" 2>/dev/null; then
        monarchy_skipped "$drive does not take ACLs; no shared Steam games there"
        return 0
    fi
    monarchy_sudo setfacl -k "$root"
    for dir in "$root/common" "$root/records" "$root/common/.downloading" "$root/common/.shadercache"; do
        [ -d "$dir" ] || monarchy_sudo install -d -g "$GAMES_GROUP" -m 2775 "$dir"
        monarchy_sudo setfacl -d -m u::rwx,g::rwx,o::rx "$dir"
    done
    games_share_tree "$root/common"
    games_share_tree "$root/records"

    for user in "$@"; do
        home=$(getent passwd "$user" | cut -d: -f6)
        [ -d "$home" ] || continue
        library=$root/players/$user
        steamapps=$library/steamapps
        prefixes=$home/.local/share/monarchy/steam/$(systemd-escape --path "$drive")/compatdata
        if ! monarchy_sudo test -d "$steamapps"; then
            monarchy_sudo install -d -o "$user" -g "$(id -gn "$user")" -m 700 "$library" "$steamapps"
            monarchy_changed "created $library"
        fi
        [ -d "$root/common/.downloading/$user" ] \
            || monarchy_sudo install -d -o "$user" -g "$GAMES_GROUP" -m 2775 "$root/common/.downloading/$user"
        monarchy_sudo runuser -u "$user" -- mkdir -p "$prefixes"
        games_ensure_mount "$user" "Shared Steam game files on $drive" "$root/common" "$steamapps/common" "$drive"
        games_ensure_link "$user" "$steamapps/downloading" "common/.downloading/$user"
        games_ensure_link "$user" "$steamapps/shadercache" common/.shadercache
        games_ensure_link "$user" "$steamapps/compatdata" "$prefixes"
    done
}

# A drive that is listed but not mounted keeps its units, so it comes back
# with its games. Taking a drive off the list retires them.
games_ensure_drives() {
    local drive user
    local -a drives
    mapfile -t drives < <(games_drives)
    for drive in "${drives[@]}"; do
        if mountpoint -q "$drive"; then
            games_ensure_drive "$drive" "$@"
            continue
        fi
        monarchy_skipped "$drive is not mounted; its shared Steam games are left as they are"
        for user in "$@"; do
            games_kept+=("$(systemd-escape --path --suffix=mount "$drive/steam/players/$user/steamapps/common")")
        done
    done
}

games_ensure_mounts() {
    local user home steamapps path unit
    games_wanted=()
    games_kept=()
    games_reload=0
    for user in "$@"; do
        home=$(getent passwd "$user" | cut -d: -f6)
        if [ ! -d "$home" ]; then
            monarchy_skipped "$user has no home directory; no shared Steam games for them"
            continue
        fi
        steamapps=$home/.local/share/Steam/steamapps
        games_ensure_mount "$user" "Shared Steam game files" "$GAMES_STEAM_COMMON" "$steamapps/common"
        case " ${games_wanted[*]} " in
            *" $(systemd-escape --path --suffix=mount "$steamapps/common") "*)
                games_ensure_downloading "$user" "$steamapps" || true
                games_ensure_shadercache "$user" "$steamapps"
                ;;
        esac
    done
    games_ensure_drives "$@"
    if [ -d "$GAMES_STEAM_OLD_DOWNLOADING" ]; then
        monarchy_sudo rmdir "$GAMES_STEAM_OLD_DOWNLOADING" 2>/dev/null \
            && monarchy_changed "removed the empty $GAMES_STEAM_OLD_DOWNLOADING"
    fi

    for path in "$GAMES_UNIT_DIR"/*.mount; do
        [ -f "$path" ] || continue
        head -n 1 "$path" | grep -qxF "$GAMES_UNIT_MARK" || continue
        unit=${path##*/}
        case " ${games_wanted[*]} ${games_kept[*]} " in
            *" $unit "*) continue ;;
        esac
        monarchy_sudo systemctl disable --now "$unit" 2>/dev/null || true
        monarchy_sudo rm -f "$path"
        games_reload=1
        monarchy_changed "removed $unit"
    done

    [ "$games_reload" = 0 ] || monarchy_sudo systemctl daemon-reload
    for unit in "${games_wanted[@]}"; do
        systemctl is-enabled -q "$unit" 2>/dev/null && systemctl is-active -q "$unit" && continue
        # A mount that cannot start must not take the wants symlink with it.
        # local-fs.target would retry it on every boot.
        if ! monarchy_sudo systemctl enable --now "$unit"; then
            monarchy_sudo systemctl disable --now "$unit" 2>/dev/null || true
            monarchy_skipped "could not mount $unit"
            continue
        fi
        monarchy_changed "mounted $unit"
    done
}

games_records_service() {
    cat <<EOF
$GAMES_UNIT_MARK
[Unit]
Description=Share Steam install records with the other players
Before=graphical-session.target
# The path unit fires on every change Steam makes to steamapps, many a second
# during a download, and the default limit then failed the unit for the rest
# of the session.
StartLimitIntervalSec=0

[Service]
Type=oneshot
ExecStart=$GAMES_RECORDS_BIN

[Install]
WantedBy=graphical-session-pre.target
EOF
}

games_records_path() {
    local drive
    cat <<EOF
$GAMES_UNIT_MARK
[Unit]
Description=Share Steam install records when they change

[Path]
PathChanged=%h/.local/share/Steam/steamapps
EOF
    while read -r drive; do
        printf 'PathChanged=%s/steam/players/%%u/steamapps\n' "$drive"
    done < <(games_drives)
    cat <<EOF
Unit=$GAMES_RECORDS_UNIT.service

[Install]
WantedBy=default.target
EOF
}

# A player's Steam with no install record for a game or tool already in
# common rewrites the whole folder, and a rewritten Proton or runtime breaks
# the other players' launches. lib/steam-records.sh passes records between
# players. Enabled globally, so every account runs it; it does nothing for an
# account not yet in the games group, such as one created since the last apply.
games_ensure_records() {
    local src=$LIB_DIR/steam-records.sh unit
    if ! monarchy_sudo cmp -s "$src" "$GAMES_RECORDS_BIN"; then
        monarchy_sudo install -Dm755 "$src" "$GAMES_RECORDS_BIN" || return 1
        monarchy_changed "installed $GAMES_RECORDS_BIN"
    fi
    for unit in service path; do
        if ! "games_records_$unit" | monarchy_sudo cmp -s - "$GAMES_USER_UNIT_DIR/$GAMES_RECORDS_UNIT.$unit"; then
            "games_records_$unit" | monarchy_sudo install -Dm644 /dev/stdin "$GAMES_USER_UNIT_DIR/$GAMES_RECORDS_UNIT.$unit" || return 1
            monarchy_changed "wrote $GAMES_RECORDS_UNIT.$unit; it runs from each player's next login"
        fi
        if [ "$(systemctl --global is-enabled "$GAMES_RECORDS_UNIT.$unit" 2>/dev/null)" != enabled ]; then
            monarchy_sudo systemctl --global enable "$GAMES_RECORDS_UNIT.$unit" >/dev/null 2>&1 || return 1
            monarchy_changed "enabled $GAMES_RECORDS_UNIT.$unit for every account"
        fi
    done
}

games_fixups_service() {
    cat <<EOF
$GAMES_UNIT_MARK
[Unit]
Description=Apply Proton's file fixups in the shared Steam library
RequiresMountsFor=$GAMES_STEAM_COMMON

[Service]
Type=oneshot
ExecStart=$GAMES_FIXUPS_BIN $GAMES_STEAM_COMMON
EOF
}

games_fixups_path() {
    local json
    cat <<EOF
$GAMES_UNIT_MARK
[Unit]
Description=Apply Proton's file fixups when a shared Proton changes

[Path]
PathChanged=$GAMES_STEAM_COMMON
EOF
    for json in "$GAMES_STEAM_COMMON"/*/steampipe_fixups.json; do
        [ -f "$json" ] && printf 'PathChanged=%s\n' "$json"
    done
    cat <<EOF
Unit=$GAMES_FIXUPS_UNIT.service

[Install]
WantedBy=multi-user.target
EOF
}

games_ensure_fixups() {
    local src=$LIB_DIR/proton-fixups.py unit reload=0 out want
    if ! monarchy_sudo cmp -s "$src" "$GAMES_FIXUPS_BIN"; then
        monarchy_sudo install -Dm755 "$src" "$GAMES_FIXUPS_BIN" || return 1
        monarchy_changed "installed $GAMES_FIXUPS_BIN"
    fi
    for unit in service path; do
        want=$("games_fixups_$unit")
        if [ "$want" != "$(monarchy_sudo cat "$GAMES_UNIT_DIR/$GAMES_FIXUPS_UNIT.$unit" 2>/dev/null)" ]; then
            printf '%s\n' "$want" | monarchy_sudo install -Dm644 /dev/stdin "$GAMES_UNIT_DIR/$GAMES_FIXUPS_UNIT.$unit" || return 1
            reload=1
            monarchy_changed "wrote $GAMES_FIXUPS_UNIT.$unit"
        fi
    done
    [ "$reload" = 0 ] || monarchy_sudo systemctl daemon-reload
    if ! systemctl is-enabled -q "$GAMES_FIXUPS_UNIT.path" 2>/dev/null; then
        monarchy_sudo systemctl enable "$GAMES_FIXUPS_UNIT.path" >/dev/null 2>&1 || return 1
        monarchy_changed "enabled $GAMES_FIXUPS_UNIT.path"
    fi
    if [ "$reload" = 1 ] || ! systemctl is-active -q "$GAMES_FIXUPS_UNIT.path"; then
        monarchy_sudo systemctl restart "$GAMES_FIXUPS_UNIT.path" || return 1
    fi
    out=$(monarchy_sudo "$GAMES_FIXUPS_BIN" "$GAMES_STEAM_COMMON") || {
        monarchy_skipped "Proton's file fixups failed for part of $GAMES_STEAM_COMMON"
        return 0
    }
    [ -z "$out" ] || monarchy_changed "${out//$'\n'/; }"
}

# Only /games is required: with a drive missing, its folder is not there and
# the walk moves on to the next.
games_groupwrite_service() {
    local commons
    commons=$(games_commons | paste -sd ' ')
    cat <<EOF
$GAMES_UNIT_MARK
[Unit]
Description=Give group write back to the shared Steam library
RequiresMountsFor=$GAMES_STEAM_COMMON

[Service]
Type=oneshot
ExecStart=$GAMES_GROUPWRITE_BIN $commons
Nice=19
IOSchedulingClass=idle
EOF
}

# Two minutes is far shorter than the gap between one player's update and
# the next player's Steam reading the same files, and a walk that changes
# nothing takes under a second.
games_groupwrite_timer() {
    cat <<EOF
$GAMES_UNIT_MARK
[Unit]
Description=Give group write back to the shared Steam library every two minutes

[Timer]
OnBootSec=2min
OnUnitActiveSec=2min
AccuracySec=15s

[Install]
WantedBy=timers.target
EOF
}

games_commons() {
    printf '%s\n' "$GAMES_STEAM_COMMON"
    games_drives | sed 's|$|/steam/common|'
}

games_window_service() {
    cat <<EOF
$GAMES_UNIT_MARK
[Unit]
Description=Give this player's Steam its own hours for game updates
Before=graphical-session.target

[Service]
Type=oneshot
ExecStart=$GAMES_WINDOW_BIN

[Install]
WantedBy=graphical-session-pre.target
EOF
}

# Before the records: they are only placed in libraries Steam knows about.
games_libraries_service() {
    cat <<EOF
$GAMES_UNIT_MARK
[Unit]
Description=Add the shared drives to this player's Steam
Before=graphical-session.target $GAMES_RECORDS_UNIT.service

[Service]
Type=oneshot
ExecStart=$GAMES_LIBRARIES_BIN

[Install]
WantedBy=graphical-session-pre.target
EOF
}

games_watch_service() {
    cat <<EOF
$GAMES_UNIT_MARK
[Unit]
Description=Report Steam problems with the shared game library
PartOf=graphical-session.target
After=graphical-session.target

[Service]
ExecStart=$GAMES_WATCH_BIN
Restart=on-failure
RestartSec=30

[Install]
WantedBy=graphical-session.target
EOF
}

# Each player's Steam updates games in the background in its own two hours,
# an hour apart from the next player's, from 1am. The file names accounts,
# so it is written on the box and never kept in the repo.
games_update_windows() {
    local user i=0 start
    printf '# monarchy: hours each player'"'"'s Steam updates games (ADR 0016)\n'
    for user in "$@"; do
        start=$(((1 + 3 * i) % 24))
        printf '%s %d %d\n' "$user" "$start" $(((start + 2) % 24))
        i=$((i + 1))
    done
}

# One file, installed by root when it differs.
games_install() {
    local mode=$1 dest=$2 tmp
    tmp=$(mktemp)
    cat >"$tmp"
    if monarchy_sudo cmp -s "$tmp" "$dest"; then
        rm -f "$tmp"
        return 1
    fi
    monarchy_sudo install -Dm"$mode" "$tmp" "$dest"
    rm -f "$tmp"
}

games_enable_global() {
    local unit=$1
    [ "$(systemctl --global is-enabled "$unit" 2>/dev/null)" = enabled ] && return 0
    monarchy_sudo systemctl --global enable "$unit" >/dev/null 2>&1 || return 1
    monarchy_changed "enabled $unit for every account"
}

# Steam writes files without group write, and a player's Steam cannot update
# files another player's Steam wrote until group write is back, so a root
# timer restores it. Each player's Steam gets its own update hours, so two
# players' Steam rarely update the same thing at once. A watcher in each
# player's session turns what still fails into a notification that opens the
# default coding agent. Nobody's Steam is closed or blocked. ADR 0016.
games_ensure_sharing() {
    local pair mode src dest unit reload=0 out
    local -a commons
    mapfile -t commons < <(games_commons)
    for pair in \
        "755 steam-groupwrite.py $GAMES_GROUPWRITE_BIN" \
        "755 steam-window.py $GAMES_WINDOW_BIN" \
        "755 steam-libraries.py $GAMES_LIBRARIES_BIN" \
        "755 steam-watch.sh $GAMES_WATCH_BIN" \
        "755 steam-agent.sh $GAMES_AGENT_BIN" \
        "644 steam-library.md $GAMES_GUIDE"; do
        read -r mode src dest <<<"$pair"
        games_install "$mode" "$dest" <"$LIB_DIR/$src" && monarchy_changed "installed $dest"
    done
    games_update_windows "$@" | games_install 644 "$GAMES_WINDOWS_FILE" \
        && monarchy_changed "wrote $GAMES_WINDOWS_FILE; each player's Steam takes its hours at their next login"

    for unit in service timer; do
        if "games_groupwrite_$unit" | games_install 644 "$GAMES_UNIT_DIR/$GAMES_GROUPWRITE_UNIT.$unit"; then
            reload=1
            monarchy_changed "wrote $GAMES_GROUPWRITE_UNIT.$unit"
        fi
    done
    [ "$reload" = 0 ] || monarchy_sudo systemctl daemon-reload
    if ! systemctl is-enabled -q "$GAMES_GROUPWRITE_UNIT.timer" 2>/dev/null; then
        monarchy_sudo systemctl enable "$GAMES_GROUPWRITE_UNIT.timer" >/dev/null 2>&1 || return 1
        monarchy_changed "enabled $GAMES_GROUPWRITE_UNIT.timer"
    fi
    if [ "$reload" = 1 ] || ! systemctl is-active -q "$GAMES_GROUPWRITE_UNIT.timer"; then
        monarchy_sudo systemctl restart "$GAMES_GROUPWRITE_UNIT.timer" || return 1
    fi

    for unit in "$GAMES_WINDOW_UNIT" "$GAMES_LIBRARIES_UNIT" "$GAMES_WATCH_UNIT"; do
        if "games_${unit#monarchy-steam-}_service" | games_install 644 "$GAMES_USER_UNIT_DIR/$unit.service"; then
            monarchy_changed "wrote $unit.service; it runs from each player's next login"
        fi
        games_enable_global "$unit.service" || return 1
    done

    out=$(monarchy_sudo "$GAMES_GROUPWRITE_BIN" "${commons[@]}") || {
        monarchy_skipped "group write could not be restored on part of ${commons[*]}"
        return 0
    }
    [ -z "$out" ] || monarchy_changed "${out//$'\n'/; }"
}

# Every Steam client listens on 127.0.0.1:57343, and a game connects there to
# reach its Steam. The first Steam on the box gets the port, so a game from
# any later Steam runs as the first one's account, or fails to reach Steam if
# that account may not play it (ValveSoftware/steam-for-linux#13914). Each
# account gets its own port instead, 20000 plus its uid, below the ephemeral
# range so nothing else takes it first. A uid too high for that keeps 57343.
# ADR 0019.
games_port_generator() {
    cat <<'EOF'
#!/bin/sh
# monarchy: each account's Steam on its own port (ADR 0019)
uid=$(id -u)
[ "$uid" -ge 1000 ] && [ "$uid" -le 12767 ] || exit 0
echo "steam_master_ipc_name_override=127.0.0.1:$((20000 + uid))"
EOF
}

# Not tied to the shared library: two people's Steam on one box is enough.
games_ensure_steam_port() {
    games_port_generator | games_install 755 "$GAMES_PORT_GENERATOR" \
        && monarchy_changed "installed $GAMES_PORT_GENERATOR; each account's Steam takes its own port at their next login"
    return 0
}

games_apply_work() {
    # 2 is "no pool", and that path has already recorded its skip. Any other
    # non-zero is a real failure the caller turns into one skip line.
    local rc=0
    games_ensure_steam_port
    games_ensure_dataset || rc=$?
    [ "$rc" -ne 2 ] || return 0
    [ "$rc" -eq 0 ] || return "$rc"
    games_ensure_layout
    local -a players
    mapfile -t players < <(games_players)
    games_ensure_group "${players[@]}"
    games_ensure_mounts "${players[@]}"
    games_ensure_records
    games_ensure_fixups
    games_ensure_sharing "${players[@]}"
}

# Nothing later in the run reads /games. An odd layout or a mount that
# fails is a skip, not a stopped install.
games_apply() {
    monarchy_substep "Steam"
    local before=${#MONARCHY_UI_SKIPPED[@]} rc=0
    games_apply_work || rc=$?
    if [ "$rc" -ne 0 ] && [ "${#MONARCHY_UI_SKIPPED[@]}" -eq "$before" ]; then
        monarchy_skipped "shared game library; later steps do not use it"
    fi
    return 0
}
