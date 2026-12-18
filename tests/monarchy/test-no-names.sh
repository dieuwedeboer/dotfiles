#!/usr/bin/env bash
# No personal names in the repo. See the No names rule in AGENTS.md.
#
# The names come from this box, so this test holds none itself: it works in a
# fork, for whoever lives there, without knowing who that is. They are every
# human account getent knows, and every name in /etc/monarchy/users.conf, which
# may name an account that lives on another box. users.conf lists only the
# people with a login screen, so it alone would miss the rest.
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../helpers.sh
source "$TEST_DIR/../helpers.sh"

conf=${MONARCHY_USERS_CONF:-/etc/monarchy/users.conf}

# home/ is the admin's own home directory content and is out of scope:
# a dotfile that greets its owner by name is not a leak of anyone else.
scan=(lib monarchy docs tests install.sh README.md AGENTS.md CONTEXT.md)

names=$(
    {
        getent passwd | awk -F: '$3 >= 1000 && $3 < 65534 { print $1 }'
        [ ! -f "$conf" ] || grep -vE '^[[:space:]]*(#|$)' "$conf" | awk '{ print $1 }'
    } | sort -u
)
[ -n "$names" ] || { echo "no-names: no human accounts and no $conf, nothing to check"; exit 0; }

found=0
while read -r name; do
    [ -n "$name" ] || continue
    # A placeholder is not a name: dad/mum/kid1 are the placeholders the
    # repo is supposed to use, and users.conf.example uses them as usernames.
    case "$name" in
        dad | mum | kid | kid[0-9]* | king | queen | serf) continue ;;
    esac
    hits=$(grep -rniE "\\b${name}\\b" "${scan[@]}" 2>/dev/null \
        | grep -v '^docs/plans/monarchy-hardening.md' || true)
    if [ -n "$hits" ]; then
        printf '%s\n' "$hits" | sed 's/^/  /' >&2
        found=1
    fi
done <<<"$names"

[ "$found" = 0 ] || fail "an account name from $conf appears in the repo"
echo "no-names: clean"
