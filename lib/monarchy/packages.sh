# shellcheck shell=bash

monarchy_filtered_packages() {
    local list="$MONARCHY_SRC/install/omarchy-base.packages"
    [ -f "$list" ] || monarchy_die "missing $list"
    local pkg sddm=0
    while read -r pkg; do
        [ -n "$pkg" ] || continue
        case "$pkg" in
            \#*) continue ;;
        esac
        if monarchy_in_list "$pkg" "${MONARCHY_PKG_DENY[@]}"; then
            continue
        fi
        [ "$pkg" != sddm ] || sddm=1
        printf '%s\n' "$pkg"
    done <"$list"
    # Monarchy's greeter, whether or not Omarchy still lists it: 4.6.0rc2
    # moved Omarchy to greetd and dropped sddm from the list.
    [ "$sddm" = 1 ] || printf 'sddm\n'
}

# This box's filtered set. The repo kept a copy once, as the list of rows a
# human had accepted; ADR 0010 replaced that with packages.allow.
monarchy_record_packages() {
    local tmp
    tmp=$(mktemp)
    monarchy_filtered_packages >"$tmp"
    monarchy_sudo mkdir -p /var/lib/monarchy
    monarchy_sudo install -m 644 "$tmp" /var/lib/monarchy/packages.installed
    rm -f "$tmp"
}

# Whether the sync package conflicts with an installed package it also
# provides: a drop-in replacement Omarchy chose over what CachyOS installed,
# such as omarchy-power-profiles-daemon. --noconfirm answers no to removing
# the old one and the whole transaction fails, so these go in on their own
# with --ask 4, as Omarchy's own migration for that swap does.
monarchy_replaces_installed() {
    local info provides conflicts name
    info=$(LC_ALL=C pacman -Si "$1" 2>/dev/null | awk '/^Repository/ { n++ } n == 1')
    provides=" $(sed -n 's/^Provides *: //p' <<<"$info" | sed 's/[<>=][^ ]*//g') "
    conflicts=$(sed -n 's/^Conflicts With *: //p' <<<"$info")
    for name in $conflicts; do
        name=${name%%[<>=]*}
        [ "$name" != None ] || continue
        [[ $provides == *" $name "* ]] || continue
        monarchy_pkg_exactly "$name" && return 0
    done
    return 1
}

# Drop from the named array the packages monarchy/packages.after-migration
# leaves to a migration this account has not run yet. omarchy-migrate runs
# after leaves, from monarchy_after_omarchy_update, and installs them itself.
monarchy_defer_to_migrations() {
    local -n _pkgs=$1
    local list="$MONARCHY_MISC/packages.after-migration"
    local state="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/migrations"
    local pkg migration kept=() p deferred
    [ -f "$list" ] || return 0
    for p in "${_pkgs[@]}"; do
        deferred=
        while read -r pkg migration; do
            [ "$pkg" = "$p" ] || continue
            [ -e "$state/$migration" ] && continue
            deferred=$migration
        done < <(grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$list")
        if [ -n "$deferred" ]; then
            monarchy_trace "$p waits for migration $deferred, which installs it"
        else
            kept+=("$p")
        fi
    done
    _pkgs=("${kept[@]}")
}

monarchy_install_packages() {
    if [ "${MONARCHY_NO_PACKAGES:-0}" = 1 ]; then
        monarchy_trace "skipping packages (--no-packages)"
        return 0
    fi

    local -a pkgs=()
    mapfile -t pkgs < <(monarchy_filtered_packages)
    [ "${#pkgs[@]}" -gt 0 ] || monarchy_die "filtered package list is empty"

    local denied
    for denied in plasma-login-manager tldr snapper limine \
        limine-mkinitcpio-hook limine-snapper-sync omarchy-dev \
        omarchy-settings omarchy-settings-dev ufw-docker; do
        if monarchy_in_list "$denied" "${pkgs[@]}"; then
            monarchy_die "denied package $denied leaked into install set"
        fi
    done
    monarchy_in_list sddm "${pkgs[@]}" \
        || monarchy_die "sddm missing from filtered package list"

    # TLP's tlp-pd Provides/Conflicts power-profiles-daemon. Omarchy's
    # session calls powerprofilesctl; keep the real daemon, not TLP.
    if monarchy_in_list power-profiles-daemon "${pkgs[@]}" && monarchy_pkg_installed tlp-pd; then
        monarchy_die "tlp-pd conflicts with power-profiles-daemon. Remove TLP first: sudo pacman -Rns tlp-pd tlp-rdw tlp && sudo systemctl unmask power-profiles-daemon.service"
    fi

    monarchy_refuse_partial_upgrade

    monarchy_defer_to_migrations pkgs

    monarchy_drop_unloadable_titlebars

    # pacman -T follows Provides (neovim satisfies nvim) in one query.
    local -a need=()
    mapfile -t need < <(pacman -T "${pkgs[@]}" || true)
    if [ "${#need[@]}" -eq 0 ]; then
        monarchy_trace "filtered leaf packages already installed (${#pkgs[@]})"
    else
        local -a swap=() rest=()
        local pkg
        for pkg in "${need[@]}"; do
            # Hyprland cannot go back to the version it pins, so the plugin
            # waits until [omarchy] rebuilds it against what the repo ships.
            if [ "$pkg" = omarchy-hyprland-titlebars ] && monarchy_titlebars_pin_stale; then
                monarchy_skipped "omarchy-hyprland-titlebars: it pins hyprland $(monarchy_titlebars_hyprland_pin), the repo has $(monarchy_repo_pkg_version hyprland)"
                continue
            fi
            if [ "$pkg" = omarchy-hyprland-titlebars ] && monarchy_titlebars_known_unloadable; then
                monarchy_skipped "omarchy-hyprland-titlebars $(monarchy_repo_pkg_version omarchy-hyprland-titlebars): this build links a library this box no longer has; it waits for the next [omarchy] build"
                continue
            fi
            if monarchy_replaces_installed "$pkg"; then swap+=("$pkg"); else rest+=("$pkg"); fi
        done
        if [ "${#swap[@]}" -gt 0 ]; then
            monarchy_log "pacman -S --ask 4 ${swap[*]}, replacing what each provides"
            monarchy_sudo pacman -S --needed --noconfirm --ask 4 "${swap[@]}"
            monarchy_changed "installed ${swap[*]} in place of the packages each replaces"
        fi
        if [ "${#rest[@]}" -gt 0 ]; then
            monarchy_log "pacman -S --needed ${#rest[@]} of ${#pkgs[@]} filtered leaf packages"
            monarchy_sudo pacman -S --needed --noconfirm "${rest[@]}"
        fi
        monarchy_trace "packages installed"
    fi
    monarchy_record_packages
    monarchy_skip_os_release_clobber
    return 0
}
