# shellcheck shell=bash
# Sourced into one shell by lib/monarchy.sh; common.sh state is in scope.
# shellcheck disable=SC2154
# How a run gets root: one polkit authorisation, asked for in Omarchy's
# dialog, held by monarchy-root for as long as the run lives. ADR 0015.
#
# sudo cannot be fed from that dialog: a polkit agent checks the password
# itself and never hands it on, and sudo wants the password. So the run's
# privileged commands go to monarchy-root instead, through a sudo shim first
# on PATH that Omarchy's update, its migrations, paru and makepkg all find
# without knowing.

MONARCHY_ROOT_HELPER=${MONARCHY_ROOT_HELPER:-/usr/lib/monarchy/monarchy-root}
MONARCHY_ROOT_SHIM_DIR=${MONARCHY_ROOT_SHIM_DIR:-/usr/lib/monarchy/shim}
MONARCHY_ROOT_POLICY=/usr/share/polkit-1/actions/org.monarchy.root.policy
MONARCHY_ROOT_LABEL="Monarchy is updating this system"

# A graphical session with the helper, the shim and the policy installed.
# Without them -- a TTY, SSH, or the first run on a box -- the run uses sudo
# as it always has.
monarchy_root_available() {
    [ "${EUID:-$(id -u)}" -ne 0 ] || return 1
    [ -n "${WAYLAND_DISPLAY:-}" ] || return 1
    [ -x "$MONARCHY_ROOT_HELPER" ] || return 1
    [ -x "$MONARCHY_ROOT_SHIM_DIR/sudo" ] || return 1
    [ -f "$MONARCHY_ROOT_POLICY" ] || return 1
    command -v pkexec >/dev/null 2>&1
}

# Start monarchy-root for this run and put the shim first on PATH. The helper
# exits when this shell does, however it ends. A run nested inside one that
# already holds it (omarchy-update execs monarchy-update) uses the outer one.
monarchy_root_start() {
    local token start_time line status
    local -a helper
    [ -z "${MONARCHY_ROOT_SOCK:-}" ] || return 0
    token=$(head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n')
    start_time=$(sed 's/.*) //' "/proc/$$/stat" | cut -d' ' -f20)
    helper=("$MONARCHY_ROOT_HELPER" --lifeline "$$" --start-time "$start_time")
    # The dialog matches a label to the command line pkexec shows, whole.
    if command -v omarchy-shell >/dev/null 2>&1; then
        omarchy-shell omarchy.polkit expect "${helper[*]}" "$MONARCHY_ROOT_LABEL" \
            >/dev/null 2>&1 || true
    fi
    coproc MONARCHY_ROOT_CO {
        exec pkexec "${helper[@]}"
    }
    printf '%s\n' "$token" >&"${MONARCHY_ROOT_CO[1]}"
    if ! IFS= read -r -t 600 line <&"${MONARCHY_ROOT_CO[0]}" || [ "${line#ready }" = "$line" ]; then
        status=0
        wait "$MONARCHY_ROOT_CO_PID" 2>/dev/null || status=$?
        case "$status" in
            126)
                # Read by monarchy_offer_agent: a dismissed dialog is a choice.
                # shellcheck disable=SC2034
                MONARCHY_NO_AGENT=1
                monarchy_die "the polkit dialog was dismissed; nothing was changed" ;;
            127) monarchy_die "no polkit agent answered. Is the Omarchy shell running? Start it with omarchy-restart-shell, or run this from a terminal" ;;
            *) monarchy_die "monarchy-root did not start (pkexec exited $status)" ;;
        esac
    fi
    MONARCHY_ROOT_SOCK=${line#ready }
    MONARCHY_ROOT_TOKEN=$token
    PATH="$MONARCHY_ROOT_SHIM_DIR:$PATH"
    MONARCHY_ROOT_SUDO="$MONARCHY_ROOT_SHIM_DIR/sudo"
    export MONARCHY_ROOT_SOCK MONARCHY_ROOT_TOKEN MONARCHY_ROOT_SUDO PATH
    monarchy_trace "root held by monarchy-root for this run ($MONARCHY_ROOT_SOCK)"
}

# End the held authorisation now rather than at exit, and prove it ended:
# the socket goes only when the helper does. Returns 1 if it is still there,
# and the caller must then not run anything it would have kept from root.
# The shim stays on PATH: with no socket it hands each sudo to the real one,
# or with MONARCHY_ROOT_EACH=1 to a pkexec of its own.
monarchy_root_stop() {
    local sock=${MONARCHY_ROOT_SOCK:-}
    [ -n "$sock" ] || return 0
    "$MONARCHY_ROOT_SHIM_DIR/sudo" --monarchy-root-stop
    unset MONARCHY_ROOT_SOCK MONARCHY_ROOT_TOKEN MONARCHY_ROOT_SUDO
    for _ in $(seq 50); do
        [ -S "$sock" ] || return 0
        sleep 0.1
    done
    monarchy_warn "monarchy-root is still listening at $sock"
    return 1
}

# The privileged files: installed by the `privilege` unit, which a run makes
# with sudo the first time and through monarchy-root after that.
monarchy_privilege_check() {
    local f
    for f in "$monarchy_lib_dir/root/monarchy-root" "$monarchy_lib_dir/root/sudo" \
        "$MONARCHY_MISC/org.monarchy.root.policy"; do
        [ -f "$f" ] || monarchy_die "missing $f"
    done
}

monarchy_privilege_apply() {
    local src dest mode
    while read -r mode src dest; do
        if monarchy_install_if_changed "$mode" "$src" "$dest"; then
            monarchy_changed "installed $dest"
        else
            monarchy_trace "$dest already current"
        fi
    done <<EOF
755 $monarchy_lib_dir/root/monarchy-root $MONARCHY_ROOT_HELPER
755 $monarchy_lib_dir/root/sudo $MONARCHY_ROOT_SHIM_DIR/sudo
644 $MONARCHY_MISC/org.monarchy.root.policy $MONARCHY_ROOT_POLICY
EOF
}
