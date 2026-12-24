# shellcheck shell=bash
# Sourced into one shell by lib/monarchy.sh; common.sh state is in scope.
# shellcheck disable=SC2154

monarchy_wrap_stub_for() {
    local name=$1
    case "$name" in
        omarchy-agent-usage-update)
            printf '%s\n' "$monarchy_lib_dir/stubs/wrap-agent-usage-update.sh"
            ;;
        omarchy-update)
            printf '%s\n' "$monarchy_lib_dir/stubs/wrap-update.sh"
            ;;
        omarchy-update-available)
            printf '%s\n' "$monarchy_lib_dir/stubs/wrap-update-available.sh"
            ;;
        omarchy-disk-speedtest)
            printf '%s\n' "$monarchy_lib_dir/stubs/wrap-disk-speedtest.sh"
            ;;
        omarchy-battery-status)
            printf '%s\n' "$monarchy_lib_dir/stubs/wrap-battery-status.sh"
            ;;
        omarchy-version|omarchy-version-branch|omarchy-version-channel)
            printf '%s\n' "$monarchy_lib_dir/stubs/wrap-version.sh"
            ;;
        omarchy-voxtype-config)
            printf '%s\n' "$monarchy_lib_dir/stubs/wrap-voxtype.sh"
            ;;
        omarchy-snapshot)
            printf '%s\n' "$monarchy_lib_dir/stubs/wrap-snapshot.sh"
            ;;
        omarchy-sudo-passwordless)
            printf '%s\n' "$monarchy_lib_dir/stubs/wrap-sudo-passwordless.sh"
            ;;
        omarchy-migrate)
            printf '%s\n' "$monarchy_lib_dir/stubs/wrap-migrate.sh"
            ;;
        omarchy-agent-skills-link)
            printf '%s\n' "$monarchy_lib_dir/stubs/wrap-agent-skills-link.sh"
            ;;
        omarchy-boot-rebuild)
            printf '%s\n' "$monarchy_lib_dir/stubs/alias-limine-mkinitcpio.sh"
            ;;
        omarchy-boot-cmdline)
            printf '%s\n' "$monarchy_lib_dir/stubs/wrap-boot-cmdline.sh"
            ;;
        omarchy-boot-backend|omarchy-update-analyze-logs|omarchy-apply-gpu-memory)
            printf '%s\n' "$monarchy_lib_dir/stubs/wrap-passthrough.sh"
            ;;
        *)
            monarchy_die "no wrap stub for $name"
            ;;
    esac
}

# $OMARCHY_PATH/bin is a full mirror of the packaged bin/, with our deny stubs
# and wraps installed over the top of the names we override.
#
# PATH precedence alone would be enough to make an override win: both
# $OMARCHY_PATH/bin and /usr/local/bin precede /usr/bin (and sudo's
# secure_path), so an allowed name needs no entry to resolve. Mirroring is not
# about precedence. It is that $OMARCHY_PATH/bin is an advertised path, not
# just a PATH element: packaged scripts resolve their siblings through it
# absolutely, and so do we.
#
#   omarchy-system-sleep-monitor  -> $OMARCHY_PATH/bin/omarchy-system-sleep-{monitor,lock}
#   omarchy-install-chromium-*    -> $OMARCHY_PATH/bin/omarchy-chromium-*-host
#   monarchy_validate_plugin_dir  -> $MONARCHY_PATH/bin/omarchy-plugin-validate
#   monarchy_install_plugins      -> $MONARCHY_PATH/bin/omarchy-shell
#
# A sparse overlay silently breaks every one of those. It broke the pre-suspend
# lock: omarchy-sleep-lock.service re-execs itself through OMARCHY_PATH, so it
# died on start, restarted forever, and never held the logind delay inhibitor.
# The session suspended unlocked and nothing said so. Mirror the whole tree;
# the cost is 441 symlinks.
#
# install(1) unlinks its destination before writing, so a stub laid over a
# mirrored symlink replaces the link rather than writing through it into the
# pacman-owned /usr/bin. The mirror must therefore come first.
monarchy_rebuild_overlay() {
    local dest="$MONARCHY_PATH/bin"
    local src_bin="$MONARCHY_SRC/bin"
    local stub="$monarchy_lib_dir/stubs/deny.sh"
    local skip="$monarchy_lib_dir/stubs/skip.sh"
    local yay="$monarchy_lib_dir/stubs/yay.sh"
    local name parent wrap_stub alias_stub

    [ -d "$src_bin" ] || monarchy_die "omarchy package bin/ missing at $src_bin"
    [ -f "$stub" ] || monarchy_die "missing $stub"
    [ -f "$skip" ] || monarchy_die "missing $skip"

    monarchy_trace "rebuild overlay $dest"
    parent=$(dirname "$dest")
    monarchy_write_to "$parent" mkdir -p "$dest"
    monarchy_write_to "$parent" find "$dest" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
    monarchy_write_to "$parent" cp -srT "$src_bin" "$dest"
    for name in "${MONARCHY_BIN_DENY[@]}"; do
        monarchy_write_to "$parent" install -m 755 "$stub" "$dest/$name"
    done
    for name in "${MONARCHY_BIN_SKIP[@]}"; do
        monarchy_write_to "$parent" install -m 755 "$skip" "$dest/$name"
    done
    for name in "${MONARCHY_BIN_WRAP[@]}"; do
        wrap_stub=$(monarchy_wrap_stub_for "$name")
        [ -f "$wrap_stub" ] || monarchy_die "missing $wrap_stub"
        monarchy_write_to "$parent" install -m 755 "$wrap_stub" "$dest/$name"
    done
    monarchy_write_to "$parent" install -m 755 "$yay" "$dest/yay"
    # Upstream's source-root check refuses a command unless it really is
    # $OMARCHY_PATH/bin/<name>, and a mirrored symlink resolves to /usr/bin.
    # Those names are copied instead; the next rebuild refreshes them.
    while read -r name; do
        monarchy_overrides "$name" && continue
        monarchy_write_to "$parent" install -m 755 "$(readlink -e "$src_bin/$name")" "$dest/$name"
    done < <(monarchy_source_root_checked "$src_bin")
    for name in "${MONARCHY_BIN_ALIAS[@]}"; do
        alias_stub=$(monarchy_alias_stub_for "$name")
        [ -f "$alias_stub" ] || monarchy_die "missing $alias_stub"
        monarchy_write_to "$parent" install -m 755 "$alias_stub" "$dest/$name"
    done

    if [ "${MONARCHY_INSTALL_SUDO_STUBS:-1}" = 1 ]; then
        monarchy_sudo mkdir -p /usr/local/bin
        for name in "${MONARCHY_BIN_DENY[@]}"; do
            monarchy_sudo install -m 755 "$stub" "/usr/local/bin/$name"
        done
        for name in "${MONARCHY_BIN_SKIP[@]}"; do
            monarchy_sudo install -m 755 "$skip" "/usr/local/bin/$name"
        done
        for name in "${MONARCHY_BIN_WRAP[@]}"; do
            wrap_stub=$(monarchy_wrap_stub_for "$name")
            monarchy_sudo install -m 755 "$wrap_stub" "/usr/local/bin/$name"
        done
        # Upstream runs these under sudo, whose secure_path has /usr/local/bin.
        for name in "${MONARCHY_BIN_ALIAS[@]}"; do
            monarchy_sudo install -m 755 "$(monarchy_alias_stub_for "$name")" "/usr/local/bin/$name"
        done
        # Anything here a list no longer names shadows the real /usr/bin one.
        monarchy_prune_stale_overlay_links
        monarchy_install_update
        monarchy_install_migrate
    fi
}

# Names in a bin/ whose command calls omarchy_security_require_source_root.
monarchy_source_root_checked() {
    local f
    for f in "$1"/*; do
        # shellcheck disable=SC2016  # a literal $0 in upstream's source
        grep -qF 'omarchy_security_require_source_root "$0"' "$(readlink -e "$f")" 2>/dev/null \
            && basename "$f"
    done
    return 0
}

# The root omarchy-update runs from. It checks that it really is
# $OMARCHY_PATH/bin/omarchy-update, and in the working prefix that name is
# the wrap that brought us here. So: a prefix of its own, every entry a link
# into the working prefix except bin/, which is the overlay with a real copy
# of omarchy-update. Rebuilt per run, so the copy is the installed version.
monarchy_build_update_root() {
    local root=$1 entry name
    case "$root" in
        ''|/) monarchy_die "refusing to rebuild an update root at '$root'" ;;
    esac
    monarchy_sudo rm -rf "$root"
    monarchy_sudo mkdir -p "$root"
    for entry in "$MONARCHY_PATH"/*; do
        [ "$(basename "$entry")" = bin ] && continue
        monarchy_sudo ln -s "$entry" "$root/$(basename "$entry")"
    done
    monarchy_sudo cp -a "$MONARCHY_PATH/bin" "$root/bin"
    # The overlay's bin/ is from the last apply, and the package may have been
    # upgraded since. 4.6.2's omarchy-update sources a helper 4.6.1 did not
    # have, and died on it before its own pacman -Syu. -n keeps the stubs.
    monarchy_sudo cp -srnT "$MONARCHY_SRC/bin" "$root/bin"
    # The commands that check their source root, copied from the package
    # tree as it is now rather than taken from the overlay, which the apply
    # only rebuilds after this run.
    # omarchy-update always: 4.5.0 dropped its source-root check, the wrap
    # stayed in this root, and the update recursed into monarchy-update.
    while read -r name; do
        [ "$name" = omarchy-update ] || ! monarchy_overrides "$name" || continue
        monarchy_sudo rm -f "$root/bin/$name"
        monarchy_sudo install -m 755 "$(readlink -e "$MONARCHY_SRC/bin/$name")" "$root/bin/$name"
        # These reset PATH and call /usr/bin/sudo by its full path, which
        # the sudo shim cannot be put in front of (omarchy-update-stay-awake
        # does, under omarchy-update's own pty). Unchanged unless a run holds
        # monarchy-root, which exports MONARCHY_ROOT_SUDO. ADR 0015.
        if grep -q '/usr/bin/sudo\b' "$root/bin/$name"; then
            # shellcheck disable=SC2016  # expanded by the copied script, not here
            monarchy_sudo sed -i 's#/usr/bin/sudo\b#${MONARCHY_ROOT_SUDO:-/usr/bin/sudo}#g' "$root/bin/$name"
        fi
    done < <({ echo omarchy-update; monarchy_source_root_checked "$MONARCHY_SRC/bin"; } | sort -u)
    # Skipped in this root only, not system-wide as bin.skip is: they still
    # run, from monarchy_after_omarchy_update, once the overlay is back.
    for name in "${MONARCHY_UPDATE_DEFERRED[@]}"; do
        monarchy_sudo install -m 755 "$monarchy_lib_dir/stubs/skip.sh" "$root/bin/$name"
    done
}

# What the real omarchy-update asks a password for after it has revoked its
# own: every sudo call in an AUR build, then the boot-chain check. Run where
# upstream puts them, an unanswered prompt failed the update between the
# upgrade and monarchy's apply over it. Moved to after the apply, the same
# unanswered prompt costs an AUR update and nothing else.
MONARCHY_UPDATE_DEFERRED=(omarchy-update-aur-pkgs omarchy-update-boot)

# Commands Omarchy calls that belong to tools this host replaces, mapped onto
# the tool that does the job here. monarchy/bin.alias lists the names.
monarchy_alias_stub_for() {
    case "$1" in
        limine-mkinitcpio|limine-update)
            printf '%s\n' "$monarchy_lib_dir/stubs/alias-limine-mkinitcpio.sh" ;;
        limine-snapper-sync)
            printf '%s\n' "$monarchy_lib_dir/stubs/alias-limine-snapper-sync.sh" ;;
        *) monarchy_die "no alias stub for $1" ;;
    esac
}

# monarchy-migrate and its rules, readable from every account.
monarchy_install_migrate() {
    local src="$monarchy_lib_dir/migrate.sh" rules tmp
    [ -f "$src" ] || monarchy_die "missing $src"
    if monarchy_install_if_changed 755 "$src" /usr/local/bin/monarchy-migrate; then
        monarchy_changed "installed /usr/local/bin/monarchy-migrate"
    fi
    rules=/var/lib/monarchy/migration-rules
    tmp=$(mktemp)
    monarchy_write_migration_rules >"$tmp"
    monarchy_sudo mkdir -p /var/lib/monarchy
    if ! monarchy_sudo cmp -s "$tmp" "$rules"; then
        monarchy_sudo install -m 644 "$tmp" "$rules"
        monarchy_changed "wrote $rules"
    fi
    rm -f "$tmp"
}

# Remove /usr/local/bin/omarchy-* symlinks that no longer resolve, and any
# that point somewhere other than a name we still override.
# The glob was omarchy-* and so never matched the bare router, `omarchy`.
# That one link outlived every prune, still pointing into the clone-era
# /usr/local/src/monarchy/omarchy, and it is the worst one to leave behind:
# `omarchy` is the CLI router behind every menu command, it is deliberately
# not overridden, and /usr/local/bin precedes /usr/bin. While the clone is on
# disk the stale router runs in any shell that does not have the overlay
# first; once the clone is removed the link dangles and shadows
# /usr/bin/omarchy, so `omarchy` stops working altogether.
#
# Real files go the same way. Everything this overlay installs into
# /usr/local/bin is a copy of a stub, and a copy outlives the row that put it
# there: dropping a name from bin.wrap left the old wrap shadowing the stock
# command, as omarchy-screensaver, omarchy-update-system-pkgs and
# omarchy-display-text-size all did. Nothing else installs omarchy-* here.
#
# Empty inventories mean they failed to load, not that nothing is overridden.
# Pruning then would take every deny stub off the sudo path and let the
# bootloader commands run, so it refuses instead.
monarchy_prune_stale_overlay_links() {
    local dir="${MONARCHY_LOCAL_BIN:-/usr/local/bin}"
    local f name
    if [ "${#MONARCHY_BIN_DENY[@]}" -eq 0 ] || [ "${#MONARCHY_BIN_WRAP[@]}" -eq 0 ]; then
        monarchy_warn "bin.deny or bin.wrap loaded empty; not pruning $dir"
        return 0
    fi
    for f in "$dir"/omarchy "$dir"/omarchy-*; do
        [ -L "$f" ] || [ -f "$f" ] || continue
        name=$(basename "$f")
        if monarchy_in_list "$name" "${MONARCHY_BIN_DENY[@]}" \
            || monarchy_in_list "$name" "${MONARCHY_BIN_WRAP[@]}" \
            || monarchy_in_list "$name" "${MONARCHY_BIN_SKIP[@]}" \
            || monarchy_in_list "$name" "${MONARCHY_BIN_ALIAS[@]}"; then
            continue
        fi
        monarchy_sudo rm -f "$f"
        monarchy_log "pruned stale overlay entry $f"
    done
}

# What the exhaustive whitelist was actually protecting against: a binary
# that reconfigures the bootloader, replaces pacman.conf, or drives snapper
# appearing upstream under a name nobody classified.
#
# Matching on content rather than on a list of 438 names is both smaller and
# stronger: it still catches a hazard that arrives under a brand new name, and
# it catches one that gets *renamed*, which a whitelist by construction
# cannot. Same shape as monarchy_check_migrations, which has always worked
# this way.
MONARCHY_BIN_HAZARD_RE='limine-entry-tool|limine-mkinitcpio|limine-install|limine-snapper|omarchy-refresh-pacman|use_omarchy_pacman_config|pacman-.*\.conf|zroot/ROOT|/etc/pam\.d/zfs-key|snapper -c|snapper create|snapper --csvout'

# The names in bin/ that match the hazard pattern and sit in neither bin.deny
# nor bin.wrap, one per line.
monarchy_unclassified_bins() {
    local src_bin="$MONARCHY_SRC/bin" f name
    [ -d "$src_bin" ] || return 0
    for f in "$src_bin"/*; do
        [ -f "$f" ] || continue
        grep -qE "$MONARCHY_BIN_HAZARD_RE" "$f" 2>/dev/null || continue
        name=${f##*/}
        monarchy_in_list "$name" "${MONARCHY_BIN_DENY[@]}" "${MONARCHY_BIN_WRAP[@]}" && continue
        printf '%s\n' "$name"
    done
}

# Unclassified hazards, held for this run as if their deny list named them.
# Called from monarchy_load_inventories, so every path that reads the lists
# -- the overlay's stubs, the filtered leaves, the migration rules -- holds
# them, --only runs included. See monarchy_check_bin_hazards.
MONARCHY_BIN_HELD=()
MONARCHY_PKG_HELD=()

monarchy_hold_unclassified() {
    local name pkg kind list="$MONARCHY_SRC/install/omarchy-base.packages"
    MONARCHY_BIN_HELD=()
    MONARCHY_PKG_HELD=()
    while IFS= read -r name; do
        [ -n "$name" ] || continue
        MONARCHY_BIN_HELD+=("$name")
        MONARCHY_BIN_DENY+=("$name")
    done < <(monarchy_unclassified_bins)
    [ -f "$list" ] || return 0
    # shellcheck source=migrate.sh
    source "$monarchy_lib_dir/migrate.sh"
    while read -r pkg; do
        case "$pkg" in ''|\#*) continue ;; esac
        monarchy_in_list "$pkg" "${MONARCHY_PKG_DENY[@]}" "${MONARCHY_PKG_ALLOW[@]}" && continue
        kind=$(monarchy_package_hazard "$pkg")
        [ -n "$kind" ] || continue
        MONARCHY_PKG_HELD+=("$pkg ($kind)")
        MONARCHY_PKG_DENY+=("$pkg")
    done <"$list"
}

# An unclassified hazard no longer stops the run. It is held instead, as if
# bin.deny named it, until a person classifies it: monarchy_hold_unclassified
# put it in MONARCHY_BIN_DENY when the inventories loaded, so the overlay
# stubs it, and the migration rules count it, so a migration that calls it
# is held as well. Classifying is still a human call; this only stops the
# update being held hostage while it waits for one.
monarchy_check_bin_hazards() {
    local name
    [ -d "$MONARCHY_SRC/bin" ] || monarchy_die "omarchy package bin/ missing at $MONARCHY_SRC/bin"
    for name in "${MONARCHY_BIN_HELD[@]}"; do
        monarchy_warn "bin/$name touches limine, snapper or pacman.conf and is unclassified; it is denied until monarchy/bin.deny or bin.wrap names it"
        monarchy_classify_later "bin/$name"
    done
    return 0
}

# Every name we claim to override must still exist upstream. A wrap or a deny
# stub for a binary that was removed is dead weight that hides a rename.
# A row naming a binary the package does not ship is stale on omarchy-dev,
# which is upstream's leading edge: the name was dropped or renamed, and a
# renamed hazard is one the classification guard never sees. On a tagged
# release the same row is usually a binary that has not shipped yet; the
# lists serve every channel (ADR 0009), so there it is only noted.
monarchy_check_overrides_exist() {
    local name missing=""
    for name in "${MONARCHY_BIN_DENY[@]}" "${MONARCHY_BIN_WRAP[@]}" "${MONARCHY_BIN_SKIP[@]}"; do
        [ -e "$MONARCHY_SRC/bin/$name" ] || missing="$missing $name"
    done
    [ -n "$missing" ] || return 0
    if [ "${MONARCHY_OMARCHY_PACKAGE:-omarchy}" = omarchy-dev ]; then
        monarchy_warn "overridden names no longer in omarchy-dev:$missing; drop or reclassify them"
        return 0
    fi
    monarchy_log "not in this release, kept for newer ones:$missing"
}

monarchy_overlay_lock_py() {
    printf '%s\n' "$monarchy_lib_dir/overlay-lock.py"
}

# Turn a prefix symlink-to-dir into a real directory of child symlinks so a
# single file can be replaced without writing into a pacman-owned path.
monarchy_explode_symlink_dir() {
    local dest=$1
    local target name tmp
    [ -L "$dest" ] || return 0
    target=$(readlink -f "$dest")
    [ -d "$target" ] || monarchy_die "expected directory behind $dest"
    tmp=$(mktemp -d)
    for name in "$target"/*; do
        [ -e "$name" ] || continue
        ln -sfn "$name" "$tmp/$(basename "$name")"
    done
    local parent
    parent=$(dirname "$dest")
    monarchy_write_to "$parent" rm -f "$dest"
    monarchy_write_to "$parent" mkdir -p "$dest"
    monarchy_write_to "$parent" mv "$tmp"/* "$dest"/
    # $tmp is ours either way: mktemp -d ran as the calling user, and the
    # move above emptied it. Strict, so a partial move is not swallowed.
    rmdir "$tmp"
}

# Both helpers return 0 when the destination changed and 1 when it was
# already byte-identical, and in that case they leave it alone entirely.
#
# This is what tells the shell restart apart from the apply that earned it.
# Rewriting the tree unconditionally meant MONARCHY_SHELL_DIRTY was set on
# every apply, so every update restarted quickshell to load QML it had
# already loaded -- the bar blinking once an update for nothing.
monarchy_overlay_replace_dir() {
    local dest=$1
    local src_copy=$2
    local parent
    parent=$(dirname "$dest")
    if [ -d "$dest" ] && diff -rq "$dest" "$src_copy" >/dev/null 2>&1; then
        rm -rf "$src_copy"
        return 1
    fi
    monarchy_write_to "$parent" rm -rf "$dest"
    monarchy_write_to "$parent" mv "$src_copy" "$dest"
    return 0
}

monarchy_overlay_replace_file() {
    local dest=$1
    local src_copy=$2
    local parent
    parent=$(dirname "$dest")
    if [ -f "$dest" ] && cmp -s "$dest" "$src_copy"; then
        rm -f "$src_copy"
        return 1
    fi
    monarchy_write_to "$parent" rm -f "$dest"
    monarchy_write_to "$parent" mv "$src_copy" "$dest"
    return 0
}

# On greetd, "<vt>\t<user>\t<name>" for each person with a login screen, in a
# temp file for overlay-lock.py --vts; on SDDM, nothing. Echoes the arguments
# to pass.
monarchy_lock_vts_args() {
    local f vt user
    [ "$(monarchy_display_manager)" = greetd ] || return 0
    f=$(mktemp)
    while read -r vt user; do
        printf '%s\t%s\t%s\n' "$vt" "$user" "$(monarchy_display_name "$user")"
    done < <(monarchy_user_vts) >"$f"
    printf -- '--vts\n%s\n' "$f"
}

monarchy_check_session_lock_overlay() {
    local py lock_dir menu
    local -a vts
    py=$(monarchy_overlay_lock_py)
    [ -f "$py" ] || monarchy_die "missing $py"
    lock_dir="$MONARCHY_SRC/shell/plugins/lock"
    menu="$MONARCHY_SRC/default/omarchy/omarchy-menu.jsonc"
    [ -f "$lock_dir/LockView.qml" ] || monarchy_die "omarchy package lock plugin missing"
    [ -f "$menu" ] || monarchy_die "omarchy package omarchy-menu.jsonc missing"
    mapfile -t vts < <(monarchy_lock_vts_args)
    python3 "$py" check lock "$lock_dir" "${vts[@]}" || monarchy_die "lock QML overlay no longer applies"
    python3 "$py" check menu "$menu" "${vts[@]}" || monarchy_die "menu overlay no longer applies"
    [ "${#vts[@]}" = 0 ] || rm -f "${vts[1]}"
}

# Copy-and-patch lock plugin + system menu. Prefix must already be linked.
monarchy_overlay_session_lock() {
    local py lock_src plugins_tmp menu_src menu_dest menu_tmp
    local -a vts
    py=$(monarchy_overlay_lock_py)
    lock_src="$MONARCHY_SRC/shell/plugins/lock"
    menu_src="$MONARCHY_SRC/default/omarchy/omarchy-menu.jsonc"
    [ -d "$lock_src" ] || monarchy_die "missing $lock_src"
    [ -f "$menu_src" ] || monarchy_die "missing $menu_src"

    monarchy_explode_symlink_dir "$MONARCHY_PATH/shell"
    # Copy the whole plugins tree. PluginRegistry finds manifests with
    # `find -type f` and does not follow directory symlinks, so exploding
    # plugins/ into child-dir-symlinks hides wallpaper, menu, and the rest.
    # Only lock/ is patched; the copy keeps the package tree untouched.
    plugins_tmp=$(mktemp -d)
    cp -a "$MONARCHY_SRC/shell/plugins"/. "$plugins_tmp"/
    mapfile -t vts < <(monarchy_lock_vts_args)
    python3 "$py" apply lock "$plugins_tmp/lock" "${vts[@]}" || {
        rm -rf "$plugins_tmp"
        monarchy_die "lock QML overlay failed"
    }
    [ "${#vts[@]}" = 0 ] || cp "$MONARCHY_MISC"/login/*.qml "$plugins_tmp/lock/"
    monarchy_overlay_replace_dir "$MONARCHY_PATH/shell/plugins" "$plugins_tmp" || true
    monarchy_trace "overlaid $MONARCHY_PATH/shell/plugins/lock"

    monarchy_explode_symlink_dir "$MONARCHY_PATH/default"
    monarchy_explode_symlink_dir "$MONARCHY_PATH/default/omarchy"
    menu_dest="$MONARCHY_PATH/default/omarchy/omarchy-menu.jsonc"
    menu_tmp=$(mktemp)
    cp -a "$menu_src" "$menu_tmp"
    python3 "$py" apply menu "$menu_tmp" "${vts[@]}" || {
        rm -f "$menu_tmp"
        monarchy_die "menu overlay failed"
    }
    [ "${#vts[@]}" = 0 ] || rm -f "${vts[1]}"
    if monarchy_overlay_replace_file "$menu_dest" "$menu_tmp"; then
        monarchy_changed "overlaid $menu_dest"
    else
        monarchy_trace "$menu_dest already current"
    fi
    return 0
}

# ---- the running shell --------------------------------------------------
#
# quickshell reads its QML once, at launch, and this session's log says
# "Configuration Loaded" exactly once no matter how long it runs. Rewriting
# $MONARCHY_PATH/shell therefore changes nothing a user can see until the
# shell is restarted -- which is how a corrected power panel sat on disk for a
# day while the bar went on showing the bug it had already fixed.
#
# Stock ends every `omarchy-update` with `omarchy-update-restart`, whose own
# comment gives the reason: "a stale process can lazy-load new files into old
# code". monarchy-update replaces that command, so it inherits the duty.
#
# Set by monarchy_overlay_shell, around the steps that write under shell/, and
# only when they actually wrote something -- a rewrite that produced identical bytes is not a
# reason to take somebody's bar away. Cleared by the restart, so --only on an
# unrelated unit never touches the shell.
MONARCHY_SHELL_DIRTY=0

# Every file under the shell tree, content and all, as one value.
#
# No overlay step can answer "did this change anything" on its own:
# monarchy_overlay_session_lock replaces the whole plugins tree from the
# package, throwing away the agent marks, and the step after it puts them
# back. Mid-sequence the tree differs from what was
# there before by construction, every single time, which is how an apply that
# changed nothing still restarted the shell. So the set is what gets measured,
# from outside.
monarchy_shell_fingerprint() {
    local dir="$MONARCHY_PATH/shell"
    [ -e "$dir" ] || { printf 'absent\n'; return 0; }
    # -L, because almost none of this tree is a real file. The working prefix
    # links `shell` at the package, and monarchy_explode_symlink_dir replaces
    # only `plugins` with a real directory -- so a plain `-type f` walked past
    # Shell.qml, Bar/, and everything else that is still a child symlink, and
    # a `shell` that was itself a symlink fingerprinted as empty. An upstream
    # release that changed any of it looked identical and the shell was never
    # restarted.
    #
    # Paths are made relative to $dir so the value does not carry the prefix
    # and a temp-prefix run can be compared with a real one.
    ( cd "$dir" 2>/dev/null || exit 0
      find -L . -type f -print0 2>/dev/null \
        | LC_ALL=C sort -z \
        | xargs -0 -r sha256sum 2>/dev/null ) \
        | sha256sum | cut -d' ' -f1
}

# The steps that write under shell/, and the one honest answer about
# whether the running shell has anything new to read.
monarchy_overlay_shell() {
    local before after
    before=$(monarchy_shell_fingerprint)
    monarchy_overlay_session_lock
    monarchy_overlay_agent_marks
    after=$(monarchy_shell_fingerprint)
    if [ "$before" = "$after" ]; then
        monarchy_trace "shell overlay already current"
        return 0
    fi
    MONARCHY_SHELL_DIRTY=1
    monarchy_changed "rewrote the shell overlay"
}

monarchy_restart_shell() {
    [ "${MONARCHY_SHELL_DIRTY:-0}" = 1 ] || return 0
    # In the bracketed update the real omarchy-update-restart runs after this,
    # from monarchy_after_omarchy_update, and it restarts the shell itself
    # along with everything else it is responsible for. Restarting here as
    # well would be the second blink this whole change exists to remove.
    if [ "${MONARCHY_DEFER_SHELL_RESTART:-0}" = 1 ]; then
        monarchy_trace "shell restart deferred to omarchy-update-restart"
        return 0
    fi
    MONARCHY_SHELL_DIRTY=0

    command -v omarchy-restart-shell >/dev/null 2>&1 || return 0
    # Only restart a shell that is up. omarchy-restart-shell launches one
    # through Hyprland when it finds none, which is wrong for an install run
    # from a TTY or over ssh: the session that owns the bar is not this one.
    OMARCHY_SHELL_IPC_TIMEOUT=0.5s omarchy-shell shell ping >/dev/null 2>&1 || {
        monarchy_trace "no running shell; the overlay applies at next login"
        return 0
    }

    # Best-effort. A locked session refuses by design, and the next login gets
    # a fresh shell regardless -- neither is a reason to fail the apply.
    if omarchy-restart-shell; then
        monarchy_changed "restarted the omarchy shell"
    else
        monarchy_log "shell restart declined; the overlay applies at next login"
    fi
    return 0
}

# Installing a package that ships the shell's files pulls them out from under
# it for a moment. The running shell sees default/omarchy/shortcuts vanish,
# drops every global shortcut it registered, and loses its watch on the file,
# so SUPER+SPACE stays dead after the file comes back. Only a restart brings
# them back.
monarchy_shell_files_replaced() {
    MONARCHY_SHELL_DIRTY=1
}

# From the EXIT trap. A run that died after replacing those files never reached
# monarchy_restart_shell or the omarchy-update-restart it defers to, and left
# the session without its hotkeys. Whatever stopped the run, the shell comes
# back before it ends.
monarchy_restart_shell_on_exit() {
    [ "${MONARCHY_SHELL_DIRTY:-0}" = 1 ] || return 0
    MONARCHY_DEFER_SHELL_RESTART=0 monarchy_restart_shell || true
}

# ---- agent marks ----------------------------------------------------------
#
# The AI panel draws a tab's mark from its own assets/<id>.svg (and an
# <id>-light.svg twin for light surfaces) and from nowhere else, so a plugin
# that adds an agent cannot bring its mark. Grok's mark ships with omarchy.
# monarchy/agent-marks holds the ones omarchy does not ship.

monarchy_agent_marks_dir() {
    printf '%s\n' "$MONARCHY_MISC/agent-marks"
}

# Once omarchy ships a mark of its own, ours is a row that does nothing but
# hide theirs. Fail, as monarchy_check_launcher_unhides does for a stale row.
monarchy_check_agent_marks() {
    local src mark
    src="$MONARCHY_SRC/shell/plugins/agents/assets"
    [ -d "$src" ] || monarchy_die "omarchy package agents assets missing"
    for mark in "$(monarchy_agent_marks_dir)"/*.svg; do
        [ -e "$mark" ] || continue
        [ ! -e "$src/$(basename "$mark")" ] \
            || monarchy_die "omarchy now ships agents/assets/$(basename "$mark"); drop monarchy/agent-marks/$(basename "$mark")"
    done
    return 0
}

# Runs after monarchy_overlay_session_lock, because shell/plugins is a fresh
# copy each apply.
monarchy_overlay_agent_marks() {
    local dir mark
    dir="$MONARCHY_PATH/shell/plugins/agents/assets"
    [ -d "$dir" ] && [ ! -L "$dir" ] \
        || monarchy_die "$dir is not a real directory; lock overlay must run first"
    for mark in "$(monarchy_agent_marks_dir)"/*.svg; do
        [ -e "$mark" ] || continue
        monarchy_write_to "$dir" cp -f "$mark" "$dir/"
    done
    monarchy_trace "overlaid $dir"
}

# ---- launcher.hides -----------------------------------------------------
#
# AppLibrary.qml reads exactly one path, $OMARCHY_PATH/default/omarchy/
# launcher.hides, and hides every desktop id in it. There is no user-level
# override and no second file it merges, so putting an application back in
# the launcher means owning that file.
#
# Owning it outright would mean never seeing a row upstream adds. So the
# overlay is subtractive: copy the omarchy list, drop the names in
# launcher.unhides, write the rest. A new upstream row still hides.

monarchy_launcher_hides_src() {
    printf '%s\n' "$MONARCHY_SRC/default/omarchy/launcher.hides"
}

# A row that upstream no longer hides is a no-op, and a no-op row is
# indistinguishable from one that works. Fail instead, the way
# monarchy_check_applications_drop does for a dropped .desktop.
monarchy_check_launcher_unhides() {
    local src name
    src=$(monarchy_launcher_hides_src)
    [ -f "$MONARCHY_MISC/launcher.unhides" ] || monarchy_die "missing launcher.unhides"
    [ -f "$src" ] || monarchy_die "omarchy package launcher.hides missing"
    for name in "${MONARCHY_LAUNCHER_UNHIDE[@]}"; do
        grep -qx -- "$name" "$src" \
            || monarchy_warn "launcher.unhides $name is no longer hidden by the omarchy launcher.hides; drop the row"
    done
    return 0
}

# Prefix must already be linked.
monarchy_overlay_launcher_hides() {
    local src dest tmp pat
    src=$(monarchy_launcher_hides_src)
    [ -f "$src" ] || monarchy_die "missing $src"

    monarchy_explode_symlink_dir "$MONARCHY_PATH/default"
    monarchy_explode_symlink_dir "$MONARCHY_PATH/default/omarchy"
    dest="$MONARCHY_PATH/default/omarchy/launcher.hides"
    # One pass, with the names as fixed whole-line patterns. -F so a name is
    # never read as a regex, -x so a row is only dropped on an exact match.
    # grep exits 1 when nothing is left to print, which is not an error here.
    tmp=$(mktemp)
    pat=$(mktemp)
    printf '%s\n' "${MONARCHY_LAUNCHER_UNHIDE[@]}" >"$pat"
    grep -vxF -f "$pat" "$src" >"$tmp" || :
    rm -f "$pat"
    if monarchy_overlay_replace_file "$dest" "$tmp"; then
        monarchy_changed "rewrote $dest"
    else
        monarchy_trace "$dest already current"
    fi
    monarchy_trace "launcher.hides unhid ${#MONARCHY_LAUNCHER_UNHIDE[@]}"
}

monarchy_install_update() {
    [ -f "$MONARCHY_SETUP" ] || monarchy_die "missing $MONARCHY_SETUP"
    monarchy_sudo rm -f /usr/local/bin/setup-monarchy
    if [ "$(readlink /usr/local/bin/monarchy-update 2>/dev/null)" = "$MONARCHY_SETUP" ]; then
        monarchy_trace "/usr/local/bin/monarchy-update already points at $MONARCHY_SETUP"
        return 0
    fi
    monarchy_sudo ln -sfn "$MONARCHY_SETUP" /usr/local/bin/monarchy-update
    monarchy_changed "installed /usr/local/bin/monarchy-update"
}

monarchy_install_user_setup() {
    local src="$monarchy_lib_dir/user-setup.sh"
    [ -f "$src" ] || monarchy_die "missing $src"
    if monarchy_install_if_changed 755 "$src" /usr/local/bin/monarchy-user-setup; then
        monarchy_changed "installed /usr/local/bin/monarchy-user-setup"
    else
        monarchy_trace "/usr/local/bin/monarchy-user-setup already current"
    fi
}

# What the notification at the end of a stopped or undecided run opens.
MONARCHY_AGENT_BIN=${MONARCHY_AGENT_BIN:-/usr/local/lib/monarchy/monarchy-agent}

monarchy_install_agent() {
    local src="$monarchy_lib_dir/agent-fix.sh"
    [ -f "$src" ] || monarchy_die "missing $src"
    if monarchy_install_if_changed 755 "$src" "$MONARCHY_AGENT_BIN"; then
        monarchy_changed "installed $MONARCHY_AGENT_BIN"
    else
        monarchy_trace "$MONARCHY_AGENT_BIN already current"
    fi
}

monarchy_install_switch_user() {
    local src="$monarchy_lib_dir/switch-user.sh"
    [ -f "$src" ] || monarchy_die "missing $src"
    # greetd has no switch-to-greeter: Ctrl+Alt+F<vt> is the switch there.
    if [ "$(monarchy_display_manager)" = greetd ]; then
        if [ -e /usr/local/bin/monarchy-switch-user ]; then
            monarchy_sudo rm -f /usr/local/bin/monarchy-switch-user
            monarchy_changed "removed /usr/local/bin/monarchy-switch-user (greetd)"
        fi
        return 0
    fi
    if monarchy_install_if_changed 755 "$src" /usr/local/bin/monarchy-switch-user; then
        monarchy_changed "installed /usr/local/bin/monarchy-switch-user"
    else
        monarchy_trace "/usr/local/bin/monarchy-switch-user already current"
    fi
}
