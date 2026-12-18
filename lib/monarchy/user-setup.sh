#!/usr/bin/env bash
# Give each person on this box a login screen. Installed as
# /usr/local/bin/monarchy-user-setup. Interactive on purpose: creating
# accounts and setting passwords is not something an apply should do.
#
# The file this writes is never committed: usernames are personal
# information and the repo is public.
set -euo pipefail

CONF=${MONARCHY_USERS_CONF:-/etc/monarchy/users.conf}

as_root() { if [ "${EUID:-$(id -u)}" -eq 0 ]; then "$@"; else sudo "$@"; fi; }

# A row from before 19 December 2026 says "<user> <role> [<vt>]"; the VT is
# then the third field, not the second.
current_vt() {
    [ -f "$CONF" ] || return 0
    awk -v u="$1" '$1==u && $0 !~ /^[[:space:]]*#/ {
        v = $2
        if (v == "king" || v == "queen" || v == "kid" || v == "serf") v = $3
        print v; exit
    }' "$CONF"
}

usage() {
    cat <<EOF
usage: monarchy-user-setup [--list]

  Walks every human account on this box and asks which screen its login
  lives on: Ctrl+Alt+F1 to F5. tty6 stays a text login, and an account with
  no screen of its own logs in there. Every account gets Omarchy and the
  shared games either way.

  Writes $CONF. Run 'monarchy-update' afterwards to apply it to the greeter.
EOF
}

case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    --list)
        if [ ! -f "$CONF" ]; then
            echo "no $CONF; nobody has a login screen of their own"
            exit 0
        fi
        printf '%-16s %s\n' USER SCREEN
        grep -vE '^[[:space:]]*(#|$)' "$CONF" | while read -r u _; do
            v=$(current_vt "$u")
            printf '%-16s %s\n' "$u" "${v:+F$v}"
        done
        exit 0
        ;;
    "") ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
esac

mapfile -t users < <(getent passwd | awk -F: '$3>=1000 && $3<65534 {print $1}' | sort)
[ "${#users[@]}" -gt 0 ] || { echo "no human accounts found" >&2; exit 1; }

echo "Enter to keep the current value, or 'none' for no login screen of its own."
echo

tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
{
    echo "# Written by monarchy-user-setup on $(date -I). Never commit this file."
    echo "# <username> <vt>   vt: 1-5, the Ctrl+Alt+F key"
} >"$tmp"

declare -A vts_taken=()
for u in "${users[@]}"; do
    cur=$(current_vt "$u")
    while :; do
        printf '  %-16s screen, Ctrl+Alt+F1 to F5 [%s]: ' "$u" "${cur:-none}"
        read -r vt </dev/tty || vt=""
        vt=${vt:-$cur}
        [ "$vt" = none ] && vt=""
        if [ -z "$vt" ]; then
            break
        elif ! [[ $vt =~ ^[1-5]$ ]]; then
            echo "    pick 1 to 5, or none"
        elif [ -n "${vts_taken[$vt]:-}" ]; then
            echo "    F$vt is already ${vts_taken[$vt]}'s"
        else
            vts_taken[$vt]=$u
            break
        fi
    done
    [ -n "$vt" ] || continue
    printf '%s %s\n' "$u" "$vt" >>"$tmp"
done

as_root mkdir -p "$(dirname "$CONF")"
as_root install -m 644 "$tmp" "$CONF"
echo
echo "Wrote $CONF:"
grep -vE '^[[:space:]]*(#|$)' "$CONF" | sed 's/^/  /' || echo "  (no login screens)"
echo
echo "Set passwords for any new account with: passwd <user>"
echo "Then run monarchy-update so the greeter picks this up."
