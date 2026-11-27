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

monarchy_user_role() {
    local want=$1
    local user role
    while read -r user role; do
        [ "$user" = "$want" ] && { printf '%s\n' "$role"; return 0; }
    done < <(monarchy_users)
    printf 'serf\n'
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
