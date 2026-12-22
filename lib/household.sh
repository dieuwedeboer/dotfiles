# shellcheck shell=bash
# The household half of a run: packages, agent home, dotfiles linked by
# mise, rEFInd, services, groups, firewall, system tweaks, hardware
# quirks, ZFS. Everything that is true of the box regardless of Omarchy.
#
# Sourced by install.sh, which is argument parsing and dispatch and nothing
# else. This used to be a hundred-line function inside install.sh -- the last
# implementation body still living there while every other one lived in lib/
# -- so the entry point could not be read without reading the work.
#
# Idempotent. Runs on a first install and on every --update, so the two entry
# points cannot drift. --only skips it: that flag is for iterating on one
# overlay unit, not for refreshing the box.
#
# Requires lib/monarchy.sh and lib/packages.sh already sourced, and
# DOTFILES_DIR and LIB_DIR set.

# mise links every file in home/ into $HOME, so a live edit is an edit to this
# checkout and shows up in `git status`. mise never commits and never prompts;
# the admin commits, by hand. See ADR 0011.
#
# An older mise rejects [bootstrap.hooks] post-dotfiles, and an unknown key in
# a conf.d file stops every mise command from parsing -- the coding agents'
# shims included. So the config is linked in only once mise can read it.
HOUSEHOLD_MISE_MIN=2026.10.4

# Run from $HOME so a mise.toml in whatever directory the run started from
# cannot add itself to the config.
household_mise() {
    (cd "$HOME" && mise "$@")
}

household_dotfiles() {
    monarchy_step "Linking dotfiles"
    local root="$DOTFILES_DIR/home"
    local conf="$HOME/.config/mise/conf.d/20-dotfiles.toml"
    local have first=0

    household_retire_chezmoi

    # Not a die: the files from the last apply are still in place.
    if ! command -v mise >/dev/null 2>&1; then
        monarchy_warn "mise not installed; dotfiles not applied"
        return 0
    fi
    have=$(household_mise --version 2>/dev/null | awk '{print $1}')
    if [ "$(printf '%s\n%s\n' "$HOUSEHOLD_MISE_MIN" "$have" | sort -V | head -n1)" != "$HOUSEHOLD_MISE_MIN" ]; then
        monarchy_warn "mise $have is older than $HOUSEHOLD_MISE_MIN; dotfiles not applied"
        return 0
    fi

    # No link at all, not merely one into a checkout that has since moved.
    [ -L "$conf" ] || first=1
    if [ "$(readlink "$conf" 2>/dev/null)" != "$DOTFILES_DIR/mise/dotfiles.toml" ]; then
        mkdir -p "$(dirname "$conf")"
        ln -sfn "$DOTFILES_DIR/mise/dotfiles.toml" "$conf"
        monarchy_changed "linked $conf"
    fi
    # Where the checkout sits is a fact about the box, so it goes in the
    # admin's ~/.config/mise/config.toml and never in the repo.
    if [ "$(household_mise settings get dotfiles.root 2>/dev/null)" != "$root" ]; then
        household_mise settings set dotfiles.root "$root"
        monarchy_changed "set mise dotfiles.root to $root"
    fi

    # The first link on a box: what is in $HOME came with the box (Omarchy's
    # seeds, the installer's defaults), not from this checkout, so the
    # checkout wins and the box's copies are kept beside it. After that, a
    # file where a link should be is a live edit, and folds back.
    if [ "$first" = 1 ]; then
        household_dotfiles_set_aside "$root" \
            "${XDG_STATE_HOME:-$HOME/.local/state}/monarchy/dotfiles-before/$(date +%Y%m%d-%H%M%S)"
    else
        household_dotfiles_fold_back "$root" || return 0
    fi

    local before=0
    household_mise dot status --missing >/dev/null 2>&1 || before=1
    if ! household_mise dot apply --yes --force; then
        monarchy_warn "mise dot apply failed; re-running is the fix. Run: mise dot apply --yes"
        return 0
    fi
    if ! household_mise dot status --missing >/dev/null 2>&1; then
        monarchy_warn "dotfiles are not all in place. Run: mise dot status"
    elif [ "$before" = 1 ]; then
        monarchy_changed "linked dotfiles from $root"
    fi

    local dirty
    dirty=$(git -C "$DOTFILES_DIR" status --short -- home mise | awk '{print $NF}' | paste -sd' ' -)
    if [ -n "$dirty" ]; then
        monarchy_left_alone "uncommitted dotfile changes, commit or discard them: $dirty"
    fi
}

# A tool that saves by rename -- sed -i, most editors, KConfig -- swaps the
# link for a regular file, and chezmoi left a copy at every target. --force
# would throw either away, so a live file is copied over its source first and
# turns up in `git diff`. mise's own status names only the first such file in
# a group, so this walks home/ itself.
household_dotfiles_fold_back() {
    local root=$1 rel target src conflict=""
    local -a stale=()
    while IFS= read -r -d '' rel; do
        rel=${rel#./}
        [ "$rel" != .claude/settings.json ] || continue
        target="$HOME/$rel"
        src=$(readlink -f "$root/$rel")
        # A link carries no content of its own, whoever made it.
        if [ -L "$target" ] || [ ! -f "$target" ]; then
            continue
        fi
        cmp -s "$target" "$src" && continue
        # Content this repo has committed before is a stale copy, not an edit.
        # That is every chezmoi copy on a box whose checkout has since been
        # pulled; folding those back would revert the pull.
        if git -C "$root" cat-file -e "$(git hash-object "$target")" 2>/dev/null; then
            stale+=("$target")
            continue
        fi
        if [ -n "$(git -C "$root" status --porcelain -- "$src")" ]; then
            conflict="$conflict $target"
            continue
        fi
        cp -- "$target" "$src"
        monarchy_changed "folded $target back into the checkout"
    done < <(cd "$root" && find . \( -type f -o -type l \) -print0)
    if [ "${#stale[@]}" -gt 0 ]; then
        monarchy_left_alone "${#stale[@]} older committed copies, linked over: $(monarchy_ui_some "${stale[@]}")"
    fi
    if [ -n "$conflict" ]; then
        monarchy_warn "these and their sources in $root both have uncommitted changes:$conflict. Keep one, then re-run; dotfiles not applied"
        return 1
    fi
}

# Move every regular file in $HOME that home/ would link over, and whose
# content differs, into $2 under its own relative path. mise's --force would
# otherwise delete it, and on a first link nothing else has a copy.
household_dotfiles_set_aside() {
    local root=$1 backup=$2 rel target src
    local -a moved=()
    while IFS= read -r -d '' rel; do
        rel=${rel#./}
        [ "$rel" != .claude/settings.json ] || continue
        target="$HOME/$rel"
        src=$(readlink -f "$root/$rel")
        if [ -L "$target" ] || [ ! -f "$target" ]; then
            continue
        fi
        cmp -s "$target" "$src" && continue
        mkdir -p "$(dirname "$backup/$rel")"
        mv -- "$target" "$backup/$rel"
        moved+=("$target")
    done < <(cd "$root" && find . \( -type f -o -type l \) -print0)
    [ "${#moved[@]}" -gt 0 ] || return 0
    monarchy_changed "first link: set aside ${#moved[@]} of this box's own files in $backup: $(monarchy_ui_some "${moved[@]}")"
}

# What chezmoi left behind that would otherwise keep running: the source link
# (a chezmoi still installed would apply a tree that is gone) and its drift
# hook, which Omarchy fires after every update. Its state database goes too;
# rollback is `chezmoi init`, not that file.
household_retire_chezmoi() {
    local hook="$HOME/.config/omarchy/hooks/post-update.d/chezmoi-drift"
    if [ -L "$HOME/.local/share/chezmoi" ]; then
        rm -f "$HOME/.local/share/chezmoi"
        monarchy_changed "removed the ~/.local/share/chezmoi link"
    fi
    if [ -f "$hook" ] && [ ! -L "$hook" ]; then
        rm -f "$hook"
        monarchy_changed "removed the chezmoi-drift hook"
    fi
    if [ -f "$HOME/.config/chezmoi/chezmoistate.boltdb" ]; then
        rm -f "$HOME/.config/chezmoi/chezmoistate.boltdb"
        rmdir "$HOME/.config/chezmoi" 2>/dev/null || true
        monarchy_changed "removed chezmoi's state"
    fi
}

household_services() {
    monarchy_step "Enabling services and groups"
    command -v systemctl >/dev/null 2>&1 || return 0
    local unit
    for unit in docker.socket sshd; do
        if ! systemctl is-enabled "$unit" >/dev/null 2>&1; then
            monarchy_sudo systemctl enable "$unit"
            monarchy_changed "enabled $unit"
        fi
    done

    # CachyOS's kernel-modules-hook keeps the running kernel's modules through
    # an upgrade and ships this unit, disabled, to move them out at the next
    # boot. Left off, every replaced kernel stayed in /usr/lib/modules, about
    # 300 MB each, and depmod kept reading them on every upgrade.
    unit=linux-modules-cleanup.service
    if [ -f "/usr/lib/systemd/system/$unit" ] \
        && ! systemctl is-enabled "$unit" >/dev/null 2>&1; then
        monarchy_sudo systemctl enable "$unit"
        monarchy_changed "enabled $unit"
    fi

    if command -v getent >/dev/null 2>&1; then
        if ! getent group docker | grep -q "$USER"; then
            monarchy_sudo usermod -aG docker "$USER"
            monarchy_changed "added $USER to the docker group"
        fi
    fi
}

household_firewall() {
    monarchy_step "Configuring the firewall"
    if ! command -v ufw >/dev/null 2>&1; then
        monarchy_skipped "ufw not installed; firewall rules"
        return 0
    fi
    # shellcheck source=ufw.sh
    source "$LIB_DIR/ufw.sh"
    local rc=0 detail=""
    detail=$(ufw_iptables_ready) || rc=$?
    case "$rc" in
        0) ;;
        1)
            monarchy_skipped "iptables cannot start (nf_tables unavailable on the running kernel); firewall rules not written"
            return 0
            ;;
        *)
            monarchy_skipped "iptables -V failed${detail:+: $detail}; firewall rules not written"
            return 0
            ;;
    esac
    ufw_apply_rules
    monarchy_log "rules written; enable/disable left alone, it persists"
}

household_tweaks() {
    monarchy_step "Applying system tweaks"
    if [ -f /etc/mkinitcpio.conf ] && grep -q "^HOOKS.*fsck" /etc/mkinitcpio.conf; then
        monarchy_sudo sed -i '/^HOOKS/s/fsck//' /etc/mkinitcpio.conf
        monarchy_changed "removed the fsck hook from mkinitcpio.conf"
    fi
    if [ -f /etc/vconsole.conf ] && ! grep -q "KEYMAP=en" /etc/vconsole.conf; then
        echo "KEYMAP=en" | monarchy_sudo tee /etc/vconsole.conf >/dev/null
        monarchy_changed "set KEYMAP=en in vconsole.conf"
    fi
}

# Two layers. The user layer -- packages, agents, dotfiles, services,
# firewall, hardware quirks -- is true of any ZFS box running Omarchy. The
# system layer -- rEFInd, initramfs and console tweaks, sanoid and the kernel
# hooks, the shared game datasets -- is written against the CachyOS pool
# layout and the ZFSBootMenu boot chain, so it runs on a Monarchy box only.
# An omarchy-zfs box gets the user layer and nothing else (ADR 0018).
household_refresh() {
    local kind=${MONARCHY_BOX:-$(monarchy_box_kind)}
    case "$kind" in
        monarchy | omarchy-zfs) ;;
        *) monarchy_die "not a Monarchy or omarchy-zfs box; nothing applied (ADR 0018)" ;;
    esac

    monarchy_section "Home base" "$MONARCHY_UI_ICON_HOME"

    # packages_install emits its own steps: pacman, AUR, unwanted.
    packages_install "$kind"

    # shellcheck source=agents.sh
    source "$LIB_DIR/agents.sh"
    monarchy_step "Setting up the agent home"
    agents_materialize_home

    household_dotfiles

    agents_restore_skills
    agents_link_claude_skills

    monarchy_step "Installing agent tools"
    agents_install_tools

    if [ "$kind" = omarchy-zfs ]; then
        # The user unit seeds this on a Monarchy box; without it Sandman
        # writes its lid override into bindings.lua, which is the checkout.
        monarchy_seed_sandman_local
        household_services
        household_firewall
        monarchy_step "Applying hardware quirks"
        "$DOTFILES_DIR/hardware/apply.sh"
        monarchy_left_alone "omarchy-zfs box: rEFInd, system tweaks, ZFS snapshots and kernel hooks, game libraries; the fork owns the system layer (ADR 0018)"
        return 0
    fi

    if [ "$(monarchy_boot_loader)" != systemd-boot ]; then
        monarchy_step "Theming rEFInd"
        # refind.sh is a subprocess, so its ledger does not reach this summary.
        # Exit 2 is "nothing to theme"; any other failure is still a leaf.
        local rc=0
        "$LIB_DIR/refind.sh" || rc=$?
        case "$rc" in
            0) ;;
            2) monarchy_skipped "no rEFInd at /boot/efi/EFI/refind; theme and memtest" ;;
            *) monarchy_skipped "rEFInd theme and memtest" ;;
        esac
    fi

    household_services
    household_firewall
    household_tweaks

    monarchy_step "Applying hardware quirks"
    "$DOTFILES_DIR/hardware/apply.sh"

    monarchy_step "Setting up ZFS snapshots"
    "$LIB_DIR/zfs.sh"

    monarchy_step "Sharing game libraries"
    # shellcheck source=games.sh
    source "$LIB_DIR/games.sh"
    games_apply

    # shellcheck source=xmcl.sh
    source "$LIB_DIR/xmcl.sh"
    xmcl_apply
}

# After Omarchy's update and the overlay, not in household_refresh: it needs
# systemd-ukify, and the kernels it publishes are the ones the upgrade left.
# zfs.sh has installed the publisher it runs by then.
household_boot_loader() {
    [ -z "${MONARCHY_ONLY:-}" ] || return 0
    [ "$(monarchy_boot_loader)" = systemd-boot ] || return 0
    monarchy_step "Booting with systemd-boot"
    monarchy_boot_switch
}
