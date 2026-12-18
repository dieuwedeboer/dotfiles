# shellcheck shell=bash
# Sourced into one shell by lib/monarchy.sh; common.sh state is in scope.
# shellcheck disable=SC2153,SC2154
#
# Account roles. The repo holds what each role gets; the box holds who is who.
# Usernames never appear in this repo: they are personal information, the repo
# is public, and a name in here would break the moment an account is renamed.

MONARCHY_USERS_CONF="${MONARCHY_USERS_CONF:-/etc/monarchy/users.conf}"
MONARCHY_ROLES="king queen kid serf"

monarchy_valid_role() {
    case " $MONARCHY_ROLES " in
        *" $1 "*) return 0 ;;
        *) return 1 ;;
    esac
}

# Emit "<username> <role>" per configured account. stdout is data: warnings
# go to stderr, because callers read this through $( ) and <( ). Missing file is not an
# error: every account is then a serf, which is the documented default.
monarchy_users() {
    local conf=${1:-$MONARCHY_USERS_CONF}
    [ -f "$conf" ] || return 0
    local user role
    while read -r user role _; do
        # Hand-edited file: a CR would make every role invalid and silently
        # demote everyone to serf.
        user=${user%$'\r'}
        role=${role%$'\r'}
        case "$user" in
            '' | \#*) continue ;;
        esac
        [ -n "$role" ] || continue
        if ! monarchy_valid_role "$role"; then
            monarchy_log "warning: unknown role '$role' for an account in $conf; treating as serf" >&2
            role=serf
        fi
        printf '%s %s\n' "$user" "$role"
    done <"$conf"
}

# Roles decide who plays games and who may change what, so an empty users.conf
# quietly makes every account a serf. With a terminal, ask now. Without one,
# say so and carry on: an absent file means every account is a serf, which is
# a valid state.
monarchy_ensure_users_conf() {
    local setup
    [ ! -f "$MONARCHY_USERS_CONF" ] || return 0
    setup=/usr/local/bin/monarchy-user-setup
    [ -x "$setup" ] || setup="$monarchy_lib_dir/user-setup.sh"
    if ! monarchy_can_prompt || [ ! -f "$setup" ]; then
        monarchy_log "warning: no $MONARCHY_USERS_CONF; every account is a serf. Run monarchy-user-setup"
        return 0
    fi
    monarchy_log "no $MONARCHY_USERS_CONF; asking for roles"
    bash "$setup" </dev/tty || monarchy_log "warning: monarchy-user-setup did not complete"
}

# The login screens: one VT per person, 1 to 5, from the optional third column
# of users.conf. tty6 is never one of them; it stays a text login for the king.
MONARCHY_MAX_VT=5

# Emit "<vt> <username>" for every account with a VT, lowest VT first. A row
# with a VT outside 1-5, a VT already taken, or an account that does not exist
# is warned about and left without a login screen of its own.
monarchy_user_vts() {
    local conf=${1:-$MONARCHY_USERS_CONF}
    [ -f "$conf" ] || return 0
    local user vt
    local -A taken=() seen=()
    while read -r user _ vt _; do
        user=${user%$'\r'}
        vt=${vt%$'\r'}
        case "$user" in
            '' | \#*) continue ;;
        esac
        [ -n "$vt" ] || continue
        if ! [[ $vt =~ ^[1-9]$ ]] || [ "$vt" -gt "$MONARCHY_MAX_VT" ]; then
            monarchy_log "warning: VT '$vt' in $conf is not 1-$MONARCHY_MAX_VT; that account gets no login screen" >&2
            continue
        fi
        if [ -n "${taken[$vt]:-}" ] || [ -n "${seen[$user]:-}" ]; then
            monarchy_log "warning: VT $vt or its account is named twice in $conf; the later row gets no login screen" >&2
            continue
        fi
        if ! getent passwd "$user" >/dev/null 2>&1; then
            monarchy_log "warning: an account in $conf does not exist; VT $vt gets no login screen" >&2
            continue
        fi
        taken[$vt]=1
        seen[$user]=1
        printf '%s %s\n' "$vt" "$user"
    done <"$conf" | sort -n
}
