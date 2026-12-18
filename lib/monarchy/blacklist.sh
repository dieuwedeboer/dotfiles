# shellcheck shell=bash
# The arrays below are read by overlay.sh, packages.sh and update.sh.
# shellcheck disable=SC2034

monarchy_load_list() {
    local file=$1
    [ -f "$file" ] || monarchy_die "missing $file"
    grep -vE '^[[:space:]]*(#|$)' "$file"
}

monarchy_load_inventories() {
    mapfile -t MONARCHY_BIN_WRAP < <(monarchy_load_list "$MONARCHY_MISC/bin.wrap")
    mapfile -t MONARCHY_BIN_DENY < <(monarchy_load_list "$MONARCHY_MISC/bin.deny")
    mapfile -t MONARCHY_BIN_SKIP < <(monarchy_load_list "$MONARCHY_MISC/bin.skip")
    mapfile -t MONARCHY_PKG_DENY < <(monarchy_load_list "$MONARCHY_MISC/packages.deny")
    mapfile -t MONARCHY_PKG_ALLOW < <(monarchy_load_list "$MONARCHY_MISC/packages.allow")
    mapfile -t MONARCHY_MIGRATE_DENY < <(monarchy_load_list "$MONARCHY_MISC/migrations.deny")
    mapfile -t MONARCHY_MIGRATE_ALLOW < <(monarchy_load_list "$MONARCHY_MISC/migrations.allow")
    mapfile -t MONARCHY_BIN_ALIAS < <(monarchy_load_list "$MONARCHY_MISC/bin.alias")
    mapfile -t MONARCHY_APP_DROP < <(monarchy_load_list "$MONARCHY_MISC/applications.drop")
    mapfile -t MONARCHY_LAUNCHER_UNHIDE < <(monarchy_load_list "$MONARCHY_MISC/launcher.unhides")
    if declare -F monarchy_hold_unclassified >/dev/null; then
        monarchy_hold_unclassified
    fi
}

monarchy_in_list() {
    local needle=$1
    shift
    local item
    for item in "$@"; do
        [ "$item" = "$needle" ] && return 0
    done
    return 1
}

# There is no whitelist any more: an unlisted name is simply not overridden,
# and resolves from /usr/bin like any other packaged binary. "Do we override
# this?" is the only question left to ask.
monarchy_overrides() {
    local name=$1
    monarchy_in_list "$name" "${MONARCHY_BIN_WRAP[@]}" \
        || monarchy_in_list "$name" "${MONARCHY_BIN_DENY[@]}" \
        || monarchy_in_list "$name" "${MONARCHY_BIN_SKIP[@]}"
}
