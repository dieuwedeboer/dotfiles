# shellcheck shell=bash
# Sourced into one shell by lib/monarchy.sh; common.sh state is in scope.
# shellcheck disable=SC2153,SC2154
#
# The accounts on this box, and which login screen each person has. The box
# holds who is who in /etc/monarchy/users.conf; usernames never appear in this
# repo: they are personal information, the repo is public, and a name in here
# would break the moment an account is renamed.
#
# There are no roles. Until 19 December 2026 each account had one (king,
# queen, kid, serf), but by then all a role still decided was who got the
# shared games, and every account gets those now.

MONARCHY_USERS_CONF="${MONARCHY_USERS_CONF:-/etc/monarchy/users.conf}"

# Every human account on the box, one per line: what getent knows with a uid
# from 1000 up to, not including, nobody's 65534, and a shell that lets them
# log in. Nix builders and container users sit in the same uid range.
monarchy_human_accounts() {
    getent passwd |
        awk -F: '$3 >= 1000 && $3 < 65534 && $7 !~ /\/(nologin|false)$/ { print $1 }' |
        sort
}

# The VTs come from users.conf, so without one nobody has a login screen of
# their own. With a terminal, ask now. Without one, say so and carry on: a box
# still on SDDM does not read the file at all.
monarchy_ensure_users_conf() {
    local setup
    [ ! -f "$MONARCHY_USERS_CONF" ] || return 0
    setup=/usr/local/bin/monarchy-user-setup
    [ -x "$setup" ] || setup="$monarchy_lib_dir/user-setup.sh"
    if ! monarchy_can_prompt || [ ! -f "$setup" ]; then
        monarchy_log "warning: no $MONARCHY_USERS_CONF; nobody has a login screen of their own. Run monarchy-user-setup"
        return 0
    fi
    monarchy_log "no $MONARCHY_USERS_CONF; asking for login screens"
    bash "$setup" </dev/tty || monarchy_log "warning: monarchy-user-setup did not complete"
}

# The login screens: one VT per person, 1 to 5, from users.conf:
#
#   <username> <vt>
#
# tty6 is never one of them; it stays a text login for whoever administers
# the box.
MONARCHY_MAX_VT=5

# Emit "<vt> <username>" for every account with a VT, lowest VT first. A row
# with a VT outside 1-5, a VT already taken, or an account that does not exist
# is warned about and left without a login screen of its own.
monarchy_user_vts() {
    local conf=${1:-$MONARCHY_USERS_CONF}
    [ -f "$conf" ] || return 0
    local user vt third
    local -A taken=() seen=()
    while read -r user vt third _; do
        user=${user%$'\r'}
        vt=${vt%$'\r'}
        third=${third%$'\r'}
        # A row from before roles went says "<user> <role> [<vt>]": the role
        # is skipped, and the VT is the field after it.
        case "$vt" in
            king | queen | kid | serf) vt=$third ;;
        esac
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
