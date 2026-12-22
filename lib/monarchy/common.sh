# shellcheck shell=bash
# Shared logging, paths, and guards. Sourced from install.sh via lib/monarchy.sh.

monarchy_lib_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# The one voice every line below speaks in. Sourced here rather than only from
# lib/monarchy.sh so a test that pulls in this file alone still formats and
# still collects warnings; ui.sh loads once however many callers ask.
# shellcheck source=ui.sh
source "$monarchy_lib_dir/ui.sh"
MONARCHY_DOTFILES=$(cd "$monarchy_lib_dir/../.." && pwd)
MONARCHY_MISC="${MONARCHY_MISC:-$MONARCHY_DOTFILES/monarchy}"
MONARCHY_SETUP="${MONARCHY_SETUP:-$MONARCHY_DOTFILES/install.sh}"

# The omarchy package owns this tree. Between omarchy and
# omarchy-settings-monarchy it holds exactly the twelve names
# monarchy_link_working_prefix links into the working prefix.
MONARCHY_SRC="${MONARCHY_SRC:-/usr/share/omarchy}"
MONARCHY_PATH="${MONARCHY_PATH:-/usr/local/share/omarchy}"
MONARCHY_CONF="${MONARCHY_CONF:-/etc/omarchy.conf}"
MONARCHY_PIN="${MONARCHY_PIN:-/etc/omarchy.lock}"
MONARCHY_LOG="${MONARCHY_LOG:-/var/log/monarchy-setup.log}"
MONARCHY_ROOT_DATASET="${MONARCHY_ROOT_DATASET:-zpcachyos/ROOT/cos/root}"
MONARCHY_ESP="${MONARCHY_ESP:-/boot/efi}"
MONARCHY_ZBM_DIR="${MONARCHY_ZBM_DIR:-$MONARCHY_ESP/EFI/zbm}"
MONARCHY_REFIND_DIR="${MONARCHY_REFIND_DIR:-$MONARCHY_ESP/EFI/refind}"
MONARCHY_ZFS_KEYFILE="${MONARCHY_ZFS_KEYFILE:-/etc/zfs/zroot.key}"
MONARCHY_MKINITCPIO_CONF="${MONARCHY_MKINITCPIO_CONF:-/etc/mkinitcpio.conf}"

# stdout always, plus one durable copy. The file is that copy when it can be
# written; journald is the fallback, so a line is never silently dropped.
#
# It used to be file-or-nothing, and the file lost. /var/log is root-owned and
# an apply runs as the user, so once a root-run had created
# /var/log/monarchy-setup.log every later [ -w ] test failed and the `|| true`
# swallowed it. Nothing was written for weeks and the log looked merely quiet.
#
# The old test was also wrong in its own terms: it accepted a writable *parent*
# for an existing unwritable file, where the append cannot open the file at
# all. The parent only matters when the file is not there yet. And the
# `2>/dev/null` sat on `[`, which writes nothing to stderr, so it hid nothing.
# The durable copy keeps its timestamp; the copy a person reads does not.
# A screenful of ISO-8601 in front of every sentence is what made the three
# voices unreadable, and the file is where you go when you need the clock.
#
# A line that starts `warning:`, `skipped:` or `error:` also lands in the
# ledger, so the call sites that already wrote those prefixes get a summary
# entry without any of them having to call a second function. The error case
# matters most: a run that monarchy_die kills still fires the summary trap,
# and a summary that said "Nothing changed." directly under a fatal error
# would be the same silence this exists to remove. `skipped:` is only for a
# leaf: later steps do not use it, so the run goes on.
#
# monarchy_trace is the same line without the terminal copy. See below.
# $1 is 1 for a line that belongs in the durable record but not on a quiet
# terminal. Everything else is shared: the timestamp is for the file, the
# journald fallback is for when the file cannot be written, and a `warning:`,
# `skipped:` or `error:` prefix feeds the summary ledger either way.
monarchy_log_line() {
    local quiet=$1
    shift
    local line
    line="$(date -Iseconds) $*"
    case "$*" in
        warning:*|skipped:*|error:*) monarchy_ui_note_warning "$*" ;;
    esac
    if [ "${VERBOSE:-0}" = 1 ]; then
        echo "$line"
    elif [ "$quiet" != 1 ]; then
        local kind=${MONARCHY_UI_KIND:-} text=$*
        case "$text" in
            warning:\ *) kind=warning text=${text#warning: } ;;
            skipped:\ *) kind=skipped text=${text#skipped: } ;;
            error:\ *) kind=error text=${text#error: } ;;
        esac
        if declare -F monarchy_ui_detail >/dev/null; then
            monarchy_ui_detail "$kind" "$text"
        else
            printf '      %s\n' "$*"
        fi
    fi
    if [ -w "$MONARCHY_LOG" ] \
        || { [ ! -e "$MONARCHY_LOG" ] && [ -w "$(dirname "$MONARCHY_LOG")" ]; }; then
        printf '%s\n' "$line" >>"$MONARCHY_LOG" 2>/dev/null && return 0
    fi
    if command -v logger >/dev/null 2>&1; then
        logger -t monarchy "$line"
    fi
    return 0
}

monarchy_log() { monarchy_log_line 0 "$*"; }

# For the ordinary case. "Already installed", "already correct", "nothing to
# do" -- true, worth keeping, and not worth a line on the terminal of someone
# watching an update they expect to be a no-op. -v brings them back, and the
# log has them regardless.
monarchy_trace() { monarchy_log_line 1 "$*"; }

# Take ownership of the log once, at the top of an apply, rather than
# elevating on every monarchy_log call. Self-healing: it re-runs whenever the
# file is not writable by whoever is running, so a change of administrator
# fixes itself on the next apply.
#
# touch before chown, never `install /dev/null`, which would truncate the
# history this exists to keep. Failure to elevate is not fatal: monarchy_log
# falls back to journald, and refusing to apply because a log file could not
# be chowned would be the wrong trade.
#
# This only fixes the file for the administrator. A deny stub run by another
# account still cannot write it, and does not need to: deny.sh calls
# `logger -t monarchy` first and unconditionally, so a block is recorded for
# every account no matter who runs it.
monarchy_ensure_log() {
    [ -d "$(dirname "$MONARCHY_LOG")" ] || return 0
    [ ! -w "$MONARCHY_LOG" ] || return 0
    # if/else rather than a && b || c: any one of the three failing has to
    # reach the warning, and the chain form reads as if-then-else when it is
    # not one.
    if ! { monarchy_sudo touch "$MONARCHY_LOG" \
        && monarchy_sudo chown "$(id -u):$(id -g)" "$MONARCHY_LOG" \
        && monarchy_sudo chmod 0644 "$MONARCHY_LOG"; }; then
        monarchy_log "warning: cannot write $MONARCHY_LOG; logging to journald only"
    fi
    return 0
}

# Something a person has to classify. Collected so the end of the run can
# point at all of it at once.
MONARCHY_CLASSIFY_LATER=()
monarchy_classify_later() {
    local item
    for item in "${MONARCHY_CLASSIFY_LATER[@]}"; do
        [ "$item" != "$1" ] || return 0
    done
    MONARCHY_CLASSIFY_LATER+=("$1")
}

# At the end of a run, from the EXIT trap: when it stopped partway, or left
# something for a person to classify, a notification that opens the default
# coding agent on it. For someone who would not know where to start, it is
# the difference between a stuck machine and a fixed one. $1 is the run's
# exit status.
#
# Not after a choice the person made: a dismissed polkit dialog or Ctrl-C.
# Not as root, whose session has no notification server. In the background,
# because the EXIT trap has just restarted the shell, which owns the
# notification server, and the toast has to wait for it to come back.
MONARCHY_NO_AGENT=${MONARCHY_NO_AGENT:-0}

monarchy_offer_agent() {
    local rc=$1 agent=${MONARCHY_AGENT_BIN:-/usr/local/lib/monarchy/monarchy-agent}
    local mode headline body urgency
    local -a items=()
    [ "$MONARCHY_NO_AGENT" != 1 ] || return 0
    [ "$rc" != 130 ] || return 0
    [ "${EUID:-$(id -u)}" -ne 0 ] || return 0
    command -v omarchy-notification-send >/dev/null 2>&1 || return 0
    [ -x "$agent" ] || agent="$monarchy_lib_dir/agent-fix.sh"
    if [ "$rc" -ne 0 ] || [ "${#MONARCHY_UI_FAILED[@]}" -gt 0 ]; then
        mode=stopped urgency=critical
        headline="Monarchy update stopped partway"
        body="Click to have an agent find out why and fix it."
        items=("${MONARCHY_UI_FAILED[@]}")
        [ "${#items[@]}" -gt 0 ] || items=("monarchy-update exited $rc")
    elif [ "${#MONARCHY_CLASSIFY_LATER[@]}" -gt 0 ]; then
        mode=classify urgency=normal
        headline="Monarchy needs a decision"
        body="${#MONARCHY_CLASSIFY_LATER[@]} new Omarchy change(s) to classify. Click for an agent's recommendation."
        items=("${MONARCHY_CLASSIFY_LATER[@]}")
    else
        return 0
    fi
    # --exec rather than a libnotify action: the Omarchy shell runs clicks
    # from its own hint. It consumes the rest of the line, so it is last, and
    # each item rides as its own word so none is reparsed as a command.
    setsid -f bash -c 'omarchy-notification-wait 2>/dev/null || true; exec "$@"' _ \
        omarchy-notification-send --urgency "$urgency" -g "$(printf '\U000f01a5')" \
        "$headline" "$body" --exec "$agent" "$mode" "${items[@]}" \
        >/dev/null 2>&1 </dev/null || true
}

monarchy_die() {
    monarchy_log "error: $*"
    echo "monarchy: $*" >&2
    exit 1
}

monarchy_sudo() {
    if [ "${EUID:-$(id -u)}" -eq 0 ]; then
        "$@"
    else
        sudo "$@"
    fi
}

# Ask for the password once and keep sudo's timestamp fresh until the run
# ends. Without this the timestamp lapsed during the long unprivileged
# stretches -- makepkg, the AUR and mise passes -- and the next elevated step
# asked again. Nobody watching meant that step timed out, after Omarchy's
# upgrade had landed and before the overlay was rebuilt over it.
#
# Not a temporary NOPASSWD drop-in: a run killed partway would leave it behind.
MONARCHY_SUDO_HOLD_PID=
monarchy_sudo_hold() {
    [ "${EUID:-$(id -u)}" -ne 0 ] || return 0
    # Through polkit wherever there is a desktop to show its dialog on; see
    # privilege.sh. sudo below is the TTY, SSH and first-install path.
    if [ -n "${MONARCHY_ROOT_SOCK:-}" ] || monarchy_root_available; then
        monarchy_root_start
        return 0
    fi
    command -v sudo >/dev/null 2>&1 || return 0
    if ! sudo -n -v 2>/dev/null; then
        monarchy_can_prompt || return 0
        monarchy_ui_flush
        sudo -v || monarchy_die "sudo is needed for the update"
    fi
    # Detached from the terminal's stdout so a wrapper that waits for EOF
    # does not wait on this, and watching $$ so it cannot outlive the run.
    (
        while kill -0 "$$" 2>/dev/null; do
            sudo -n -v 2>/dev/null || exit 0
            sleep 50
        done
    ) </dev/null >/dev/null 2>&1 &
    MONARCHY_SUDO_HOLD_PID=$!
}

monarchy_sudo_release() {
    monarchy_root_stop || return 1
    [ -n "$MONARCHY_SUDO_HOLD_PID" ] || return 0
    kill "$MONARCHY_SUDO_HOLD_PID" 2>/dev/null || true
    MONARCHY_SUDO_HOLD_PID=
}

# Set before Omarchy's upgrade and cleared only once monarchy has been applied
# over it. Between those two points the box runs new upstream packages under
# an old overlay, which is how a launcher binding goes missing. A run that
# stops there leaves this behind, so the next run says what happened.
MONARCHY_INCOMPLETE="${MONARCHY_INCOMPLETE:-${XDG_STATE_HOME:-$HOME/.local/state}/monarchy/apply-incomplete}"

monarchy_mark_incomplete() {
    mkdir -p "$(dirname "$MONARCHY_INCOMPLETE")"
    date -Iseconds >"$MONARCHY_INCOMPLETE"
}

monarchy_clear_incomplete() {
    rm -f "$MONARCHY_INCOMPLETE"
}

# Left by an update or apply that exited non-zero, and cleared by one that
# finished whole. The bar's update icon reads it through the
# omarchy-update-available wrap, so a stopped run stays one click from a retry
# after its window and notification are gone. Ctrl-C is the person's own
# choice and leaves it as it was.
MONARCHY_STOPPED="${MONARCHY_STOPPED:-${XDG_STATE_HOME:-$HOME/.local/state}/monarchy/last-run-stopped}"

monarchy_record_outcome() {
    local rc=$1 mode=$2
    case "$mode" in update | apply | full) ;; *) return 0 ;; esac
    [ "${EUID:-$(id -u)}" -ne 0 ] || return 0
    if [ "$rc" -eq 0 ]; then
        [ -n "${MONARCHY_ONLY:-}" ] || rm -f "$MONARCHY_STOPPED"
    elif [ "$rc" -ne 130 ]; then
        mkdir -p "$(dirname "$MONARCHY_STOPPED")"
        printf '%s exited %s\n' "$(date -Iseconds)" "$rc" >"$MONARCHY_STOPPED"
    fi
    command -v omarchy-shell >/dev/null 2>&1 \
        && omarchy-shell -q omarchy.system-update refresh >/dev/null 2>&1 </dev/null
    return 0
}

monarchy_report_incomplete() {
    [ -f "$MONARCHY_INCOMPLETE" ] || return 0
    # With upgrades pending, a run without Omarchy's update stops on them.
    local retry="monarchy-update --no-omarchy-update"
    [ -z "$(monarchy_pending_upgrades)" ] || retry=monarchy-update
    monarchy_warn "Omarchy's update landed but monarchy was not applied over it; run: $retry"
}

# Run one command against a destination, elevating only when the directory
# that has to be written is not already writable. The overlay is built as the
# user on a temp prefix in tests and as root on a real box; this is the only
# difference between those two paths.
# True when there is a real terminal to ask on. The Omarchy menu wraps
# omarchy-update, which execs monarchy-update with no tty, so anything that
# asks has to know whether anyone can answer.
monarchy_can_prompt() {
    [ "${MONARCHY_NONINTERACTIVE:-0}" != 1 ] || return 1
    [ -t 0 ] && [ -t 1 ]
}

monarchy_write_to() {
    local dir=$1
    shift
    if [ -w "$dir" ]; then
        "$@"
    else
        monarchy_sudo "$@"
    fi
}

# install(1), but only when the destination is not already the file it should
# be. Returns 0 when it wrote and 1 when there was nothing to do, so a caller
# can report a change it actually made. Elevates the way monarchy_write_to
# does: by asking the destination directory, not the caller.
monarchy_install_if_changed() {
    local mode=$1 src=$2 dest=$3
    local parent
    parent=$(dirname "$dest")
    if [ -f "$dest" ] && cmp -s "$src" "$dest"; then
        return 1
    fi
    monarchy_write_to "$parent" mkdir -p "$parent"
    monarchy_write_to "$parent" install -m "$mode" "$src" "$dest"
    return 0
}

# Which Omarchy package and [omarchy] channel this box runs. A fact about the
# box, not the repo (ADR 0009): read from what is installed and from
# pacman.conf. A fresh box gets omarchy on stable. Setting either variable
# in the environment is how a box is moved; see docs/monarchy-install.md.
monarchy_load_channel() {
    local conf=${MONARCHY_PACMAN_CONF:-/etc/pacman.conf}
    if [ -z "${MONARCHY_OMARCHY_PACKAGE:-}" ]; then
        if monarchy_pkg_exactly omarchy-dev; then
            MONARCHY_OMARCHY_PACKAGE=omarchy-dev
        else
            MONARCHY_OMARCHY_PACKAGE=omarchy
        fi
    fi
    if [ -z "${MONARCHY_OMARCHY_CHANNEL:-}" ]; then
        MONARCHY_OMARCHY_CHANNEL=$(monarchy_pacman_conf_channel "$conf")
        : "${MONARCHY_OMARCHY_CHANNEL:=stable}"
    fi
    # Each Omarchy package has its own settings package, pinned to it.
    # shellcheck disable=SC2034
    case "$MONARCHY_OMARCHY_PACKAGE" in
        omarchy) MONARCHY_SETTINGS_UPSTREAM=omarchy-settings ;;
        omarchy-dev) MONARCHY_SETTINGS_UPSTREAM=omarchy-settings-dev ;;
        *) monarchy_die "MONARCHY_OMARCHY_PACKAGE must be omarchy or omarchy-dev, not $MONARCHY_OMARCHY_PACKAGE" ;;
    esac
    case "$MONARCHY_OMARCHY_CHANNEL" in
        stable|rc|edge) ;;
        *) monarchy_die "MONARCHY_OMARCHY_CHANNEL must be stable, rc or edge, not $MONARCHY_OMARCHY_CHANNEL" ;;
    esac
    # Every channel carries an omarchy-dev, but only edge keeps it current.
    if [ "$MONARCHY_OMARCHY_PACKAGE" = omarchy-dev ] && [ "$MONARCHY_OMARCHY_CHANNEL" != edge ]; then
        monarchy_warn "omarchy-dev on $MONARCHY_OMARCHY_CHANNEL is a stale build; omarchy-dev is only current on edge"
    fi
    MONARCHY_OMARCHY_SERVER="${MONARCHY_OMARCHY_SERVER:-https://pkgs.omarchy.org/$MONARCHY_OMARCHY_CHANNEL}"
    monarchy_trace "tracking $MONARCHY_OMARCHY_PACKAGE on $MONARCHY_OMARCHY_CHANNEL"
}

# The channel the [omarchy] section's Server names, or nothing.
monarchy_pacman_conf_channel() {
    [ -r "$1" ] || return 0
    awk '
        /^\[/ { in_omarchy = ($0 == "[omarchy]"); next }
        in_omarchy && /^Server[[:space:]]*=/ {
            if (match($0, /pkgs\.omarchy\.org\/[a-z]+\//)) {
                print substr($0, RSTART + 17, RLENGTH - 18)
                exit
            }
        }
    ' "$1"
}

monarchy_assert_root_pre_update_snapshot() {
    if ! zfs list -t snapshot -H -o name -d 1 "$MONARCHY_ROOT_DATASET" 2>/dev/null \
        | grep -q '@pre-update-'; then
        monarchy_die "no pre-update snapshot on $MONARCHY_ROOT_DATASET after running the helper"
    fi
}

monarchy_install_snapshot_helper() {
    local helper=/root/.local/bin/zfs-snapshot-pre-update.sh
    local src="$MONARCHY_DOTFILES/home/.local/bin/zfs-snapshot-pre-update"
    [ -f "$src" ] || monarchy_die "missing $src"
    if monarchy_sudo test -x "$helper" && monarchy_sudo grep -q ROOT_DATASET "$helper"; then
        return 0
    fi
    monarchy_log "installing snapshot helper to $helper"
    monarchy_sudo mkdir -p /root/.local/bin
    monarchy_sudo install -m 755 "$src" "$helper"
}

monarchy_snapshot_first() {
    local helper=/root/.local/bin/zfs-snapshot-pre-update.sh
    if [ "${MONARCHY_SNAPSHOT_DONE:-0}" = 1 ]; then
        return 0
    fi
    monarchy_install_snapshot_helper
    if ! monarchy_sudo test -x "$helper"; then
        monarchy_die "missing $helper"
    fi
    monarchy_trace "snapshot via $helper"
    monarchy_sudo "$helper"
    monarchy_assert_root_pre_update_snapshot
    MONARCHY_SNAPSHOT_DONE=1
}

monarchy_assert_zfs_layout() {
    local fstype source
    fstype=$(findmnt -n -o FSTYPE / 2>/dev/null || true)
    source=$(findmnt -n -o SOURCE / 2>/dev/null || true)
    [ "$fstype" = "zfs" ] || monarchy_die "root fstype is '$fstype', expected zfs"
    [ "$source" = "$MONARCHY_ROOT_DATASET" ] || monarchy_die "root dataset is '$source', expected $MONARCHY_ROOT_DATASET"
    [ "$source" != "zroot/ROOT/default" ] || monarchy_die "refusing Omarchy-native dataset $source"
}

# Which kind of box this is, read from the box rather than recorded anywhere
# (ADR 0018, after ADR 0009's channel):
#
#   monarchy     CachyOS on a ZFS root: the household layer, then the overlay.
#   omarchy-zfs  built from omarchy-on-zfs, the fork that carries ZFS inside
#                Omarchy itself: the household's user layer only. The fork
#                already patches what the overlay patches, so the overlay's
#                guards refuse it, rightly.
#   unknown      neither. Nothing runs, the household refresh included.
#
# [omarchy-zfs] is checked first because it is what the fork's installer
# writes and what keeps its packages winning over [omarchy]. A fork box that
# later takes the CachyOS kernels keeps that section, and its os-release
# still says omarchy, so it stays this kind.
monarchy_box_kind() {
    local os_release=${MONARCHY_OS_RELEASE:-/etc/os-release}
    local conf=${MONARCHY_PACMAN_CONF:-/etc/pacman.conf}
    local fstype id
    fstype=${MONARCHY_ROOT_FSTYPE:-$(findmnt -n -o FSTYPE / 2>/dev/null || true)}
    if [ "$fstype" != zfs ]; then
        echo unknown
        return 0
    fi
    if grep -q '^\[omarchy-zfs\]' "$conf" 2>/dev/null; then
        echo omarchy-zfs
        return 0
    fi
    id=$(awk -F= '$1=="ID"{gsub(/"/,""); print $2}' "$os_release" 2>/dev/null || true)
    if [ "$id" = cachyos ]; then
        echo monarchy
        return 0
    fi
    echo unknown
}

monarchy_assert_os_release() {
    local id
    id=$(awk -F= '$1=="ID"{gsub(/"/,""); print $2}' /etc/os-release 2>/dev/null || true)
    [ "$id" = "cachyos" ] || monarchy_die "/etc/os-release ID is '$id', expected cachyos"
}

# pacman -Q follows Provides: neovim satisfies nvim, emacs-wayland
# satisfies emacs. Use this when asking "is this name already covered?"
monarchy_pkg_installed() {
    command -v pacman >/dev/null 2>&1 || return 1
    pacman -Q "$1" >/dev/null 2>&1
}

# True only if a package with this exact name is installed. Needed before
# pacman -R: emacs-wayland provides emacs, but -R emacs then says
# "target not found".
monarchy_pkg_exactly() {
    command -v pacman >/dev/null 2>&1 || return 1
    local got
    got=$(pacman -Qq "$1" 2>/dev/null) || return 1
    [ "$got" = "$1" ]
}

monarchy_refuse_bootloader() {
    [ "$(monarchy_boot_loader)" = systemd-boot ] || [ -d "$MONARCHY_REFIND_DIR" ] \
        || monarchy_die "rEFInd missing at $MONARCHY_REFIND_DIR"
    [ -d "$MONARCHY_ZBM_DIR" ] || monarchy_die "ZFSBootMenu missing at $MONARCHY_ZBM_DIR"
    # monarchy-boot-stub *provides* these names, and monarchy_pkg_installed
    # follows Provides, so it would refuse our own stub. Only a package
    # actually called limine* is a problem.
    local p
    for p in limine limine-mkinitcpio-hook limine-snapper-sync; do
        monarchy_pkg_exactly "$p" && monarchy_die "the real $p is installed"
    done
    # The hook that made this a brick risk rather than dead weight: HookDir
    # wins over /usr/share/libalpm/hooks by filename, so this shadows the
    # stock mkinitcpio hook and hands ESP entries to limine-entry-tool.
    [ -f /etc/pacman.d/hooks/90-mkinitcpio-install.hook ] \
        && monarchy_die "limine's mkinitcpio hook is shadowing the stock one"
    return 0
}

monarchy_refuse_snapper() {
    monarchy_pkg_exactly snapper && monarchy_die "the real snapper is installed"
    return 0
}

# Any kernel may run, Omarchy's included, while one stays installed whose ZFS
# module comes from a package rather than DKMS. ADR 0008. The pacman hooks in
# etc/pacman.d/hooks hold the same line during a transaction; this catches a
# box that lost its fallback some other way.
monarchy_require_fallback_kernel() {
    # shellcheck source=../zfs-kernel.sh
    source "$MONARCHY_DOTFILES/lib/zfs-kernel.sh"
    local fallback
    fallback=$(zk_fallback_kvers)
    [ -n "$fallback" ] \
        || monarchy_die "no kernel with a packaged ZFS module is installed; install linux-cachyos and linux-cachyos-zfs before anything else (ADR 0008)"
    monarchy_trace "fallback kernels: $(printf '%s' "$fallback" | awk '{ print $2 }' | paste -sd' ')"
}

# `omarchy` or `omarchy-dev` is installed on purpose now; neither has a
# scriptlet. What must never be installed is a settings package that carries
# upstream's post_install: it does
# `rm -f /etc/os-release` and overwrites nsswitch.conf, faillock.conf,
# plymouthd.conf and /etc/skel/.bashrc on every upgrade.
# omarchy-settings-monarchy provides the name without the scriptlet, and
# monarchy_pkg_exactly does not match a package by what it provides.
monarchy_skip_os_release_clobber() {
    monarchy_assert_os_release
    local p
    for p in omarchy-settings omarchy-settings-dev; do
        monarchy_pkg_exactly "$p" && monarchy_die "$p is installed; it clobbers /etc/os-release"
    done
    return 0
}

monarchy_skip_autologin() {
    local f
    for f in /etc/plasmalogin.conf /etc/plasmalogin.conf.d/* /etc/sddm.conf.d/*; do
        [ -f "$f" ] || continue
        if grep -Eq '^[[:space:]]*User=[[:space:]]*[^[:space:]]+' "$f"; then
            if grep -Eq '^\[Autologin\]' "$f"; then
                monarchy_die "autologin User= set in $f"
            fi
        fi
    done
    return 0
}

# Keyfile is on disk and listed in mkinitcpio FILES, so the host zfs hook
# will not prompt. Plymouth may sit in front of zfs in that case only.
monarchy_zfs_keyfile_in_initramfs() {
    local conf=${1:-$MONARCHY_MKINITCPIO_CONF}
    local key=${2:-$MONARCHY_ZFS_KEYFILE}
    [ -f "$key" ] || return 1
    [ -f "$conf" ] || return 1
    grep -E '^FILES=' "$conf" | grep -Fq "$key"
}

# The unlock hook asks through Plymouth, so Plymouth goes in front of zfs.
monarchy_unlock_hook_in_initramfs() {
    local conf=${1:-$MONARCHY_MKINITCPIO_CONF}
    [ -f "$conf" ] && grep -E '^HOOKS=' "$conf" | tail -n 1 | grep -q 'zfs monarchy-unlock'
}

monarchy_skip_plymouth_zfs() {
    monarchy_pkg_installed plymouth-zfs && monarchy_die "plymouth-zfs is installed"
    if [ -f "$MONARCHY_MKINITCPIO_CONF" ]; then
        if grep -E '^HOOKS=' "$MONARCHY_MKINITCPIO_CONF" | grep -q 'plymouth.*zfs'; then
            monarchy_unlock_hook_in_initramfs || monarchy_zfs_keyfile_in_initramfs \
                || monarchy_die "plymouth appears before zfs without $MONARCHY_ZFS_KEYFILE in FILES"
        fi
    fi
    return 0
}

monarchy_refuse_dataset_rename() {
    [ -f /etc/pam.d/zfs-key ] && monarchy_die "/etc/pam.d/zfs-key exists; refusing Omarchy PAM homes"
    return 0
}

# The omarchy package ships this hook, and it is AbortOnFail on every
# upgrade. Monarchy drives updates through monarchy-update, so the hook has
# to be switched off -- an empty file of the same name under HookDir is the
# documented way. Absent upstream hook means nothing to mask.
monarchy_disable_omarchy_update_guard() {
    local hook=/usr/share/libalpm/hooks/00-omarchy-update-guard.hook
    local masked=/etc/pacman.d/hooks/00-omarchy-update-guard.hook
    [ -e "$hook" ] || return 0
    [ -f "$masked" ] || monarchy_die "Omarchy update guard is active; $masked missing"
    [ -s "$masked" ] && monarchy_die "$masked must be empty to mask the update guard"
    return 0
}

# --- the seed ledger ------------------------------------------------------
#
# Apply seeds. It may turn on a thing that has never been on; it may not turn
# back on a thing that was on and is now off. See
# docs/adr/0002-apply-seeds-it-does-not-reverse.md.
#
# Most of the user unit needs no ledger for this, because the thing it would
# create is its own marker: monarchy_copy_if_missing looks at the destination,
# and a plugin directory under ~/.config/omarchy/plugins says the plugin has
# already been seeded. Two cases have no such marker, because "off" and "never
# touched" are the same state on disk:
#
#   units  a systemd --user unit reports `disabled` whether the operator
#          disabled it or it has simply never been enabled
#   pkg    an absent package was either never installed or removed on purpose
#
# For those the ledger is the marker. It lives in the user's state directory,
# next to the migration markers Omarchy itself keeps, because which widgets
# and packages this person wants is a fact about this account -- not about
# this repo.
# The two inventories the ledger governs, named here rather than inline at
# their call sites so the bootstrap below and the seeding itself cannot drift
# into disagreeing about what a seeded box has had done to it.
#
# Units: the Omarchy user units a fresh account gets switched on once. A unit
# upstream adds later is not in this list, gets no bootstrap marker, and so
# still gets its one seeding on the next apply.
MONARCHY_SEEDED_UNITS=(
    bt-agent.service
    omarchy-recover-internal-monitor.service
    omarchy-sleep-lock.service
    omarchy-migrate-notify.service
    omarchy-fcitx5.service
    omarchy-crash-watch.service
)

# Packages installed through omarchy-pkg-add on a fresh account. Leaf
# packages from omarchy-base.packages are not here: those are pacman's, and
# monarchy_install_packages owns that list.
MONARCHY_SEEDED_PKGS=(
    spotify
    signal-desktop
    cursor-bin
    cursor-cli
    omakade
)

monarchy_seed_dir() {
    printf '%s\n' "$HOME/.local/state/monarchy/seeded/${1:?seed kind is required}"
}

monarchy_seeded() {
    local kind=$1 name=$2
    [ -e "$(monarchy_seed_dir "$kind")/$name" ]
}

monarchy_mark_seeded() {
    local kind=$1 name=$2 dir
    dir=$(monarchy_seed_dir "$kind")
    mkdir -p "$dir"
    : >"$dir/$name"
}

# A box that has already been through user setup has had every seeding this
# ledger governs done to it, long before the ledger existed. Without this it
# would get exactly one more unwanted re-impose -- the disabled unit switched
# back on, the removed package reinstalled -- and only then start behaving.
#
# The signal is Omarchy's own first-run marker, which monarchy_mark_first_run_done
# writes at the end of every user apply. Ledger absent and that marker present
# means an established box, so everything is recorded as seeded without
# anything being enabled or installed to record it.
monarchy_seed_ledger_bootstrap() {
    local root="$HOME/.local/state/monarchy/seeded"
    local first_run="$HOME/.local/state/omarchy/first-run-user"
    [ ! -d "$root" ] || return 0
    [ -f "$first_run" ] || return 0
    local name
    # Only units this box actually has. A unit a later Omarchy release adds is
    # not on disk yet, so a marker for it now would cancel the one seeding it
    # is owed when it arrives -- which is exactly what monarchy_seed_user_unit
    # takes care not to do.
    if command -v systemctl >/dev/null 2>&1; then
        for name in "${MONARCHY_SEEDED_UNITS[@]}"; do
            systemctl --user list-unit-files "$name" >/dev/null 2>&1 || continue
            monarchy_mark_seeded units "$name"
        done
    fi
    # Packages are marked whether or not they are installed, and that is the
    # point: an absent one on an established box is the case this whole ledger
    # exists for. It is also the one thing here that cannot be verified --
    # "removed on purpose" and "the install has been failing" look identical
    # from outside -- so the report says only that it is not installed, and
    # names the command to add it. See ADR 0002.
    for name in "${MONARCHY_SEEDED_PKGS[@]}"; do
        monarchy_mark_seeded pkg "$name"
    done
    monarchy_trace "recorded an established box as already seeded; nothing re-imposed"
}
