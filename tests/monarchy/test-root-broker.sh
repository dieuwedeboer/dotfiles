#!/usr/bin/env bash
# monarchy-root holds a run's one polkit authorisation (ADR 0015). Two ways it
# can strand someone:
#
#  - A run with no terminal that cannot get a command through to root stops
#    between Omarchy's packages and the overlay rebuilt over them. That is how
#    the first 4.6.0rc1 update left the shell crash-looping.
#  - Root that outlives the moment it was meant to end. The AUR pass runs
#    third-party code once monarchy_root_stop says the helper is gone, and a
#    killed run is trusted to leave nothing listening.
#
# The real helper, the real shim and the real start and stop functions, with
# pkexec answered by running the helper as the test user. No sudo, no tty.
# The cases are code for the run's shell, so they are single-quoted.
# shellcheck disable=SC2016
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../helpers.sh
source "$TEST_DIR/../helpers.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/bin" "$WORK/shim" "$WORK/run"
cp "$REPO/lib/monarchy/root/sudo" "$WORK/shim/sudo"
cat >"$WORK/bin/pkexec" <<'EOF'
#!/bin/sh
exec "$@"
EOF
chmod +x "$WORK/bin/pkexec" "$WORK/shim/sudo"

# A run: library loaded, helper started, then whatever the case asks.
run() {
    env -i HOME="$HOME" PATH="$WORK/bin:/usr/bin" XDG_RUNTIME_DIR="$WORK/run" \
        MONARCHY_LOG=/dev/null MONARCHY_ROOT_HELPER="$REPO/lib/monarchy/root/monarchy-root" \
        MONARCHY_ROOT_SHIM_DIR="$WORK/shim" REPO="$REPO" \
        bash -c '
            set -euo pipefail
            source "$REPO/lib/monarchy.sh"
            monarchy_root_start </dev/null
            '"$1" </dev/null
}

sockets() {
    find "$WORK/run" -type s 2>/dev/null | wc -l
}

# A command reaches the helper with the caller's stdin and gives back its
# output and exit status.
out=$(run 'printf in | sudo sh -c "cat; echo \" from \$SUDO_USER\"; exit 7" || echo "status $?"')
[ "$out" = "in from $(id -un)
status 7" ] || fail "command through the helper gave: $out"

# The run ending takes the helper with it.
run 'sudo true' >/dev/null
for _ in $(seq 50); do
    [ "$(sockets)" = 0 ] && break
    sleep 0.1
done
[ "$(sockets)" = 0 ] || fail "the helper outlived the run that started it"

# So does the run being killed.
run 'sudo true; kill -KILL $$' >/dev/null 2>&1 || true
for _ in $(seq 50); do
    [ "$(sockets)" = 0 ] && break
    sleep 0.1
done
[ "$(sockets)" = 0 ] || fail "the helper outlived a killed run"

# After a stop that reports success, nothing answers on the old socket and
# sudo no longer reaches the helper. The token is kept back from the run's
# environment, so the old socket is offered it directly.
out=$(run '
    sock=$MONARCHY_ROOT_SOCK token=$MONARCHY_ROOT_TOKEN
    monarchy_root_stop
    echo "stopped $?"
    [ -S "$sock" ] && echo "socket still there"
    [ -z "${MONARCHY_ROOT_SOCK:-}${MONARCHY_ROOT_TOKEN:-}" ] && echo "token gone"
    MONARCHY_ROOT_SOCK=$sock MONARCHY_ROOT_TOKEN=$token sudo true 2>/dev/null && echo "helper still answers"
    true
')
[ "$out" = "stopped 0
token gone" ] || fail "stop left this behind: $out"

echo "$TEST_NAME: passed"
