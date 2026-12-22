#!/usr/bin/env bash
# Package install and Omarchy clash de-dupe. Sourced from install.sh.
# packages_install runs before Monarchy. packages_strip_omarchy_owned runs
# after apply/update, so converting machines keep pacman emacs/bun/gh, the
# Spotify or Discord flatpaks, curl-pipe cursor-agent, and python-pipx until
# apply has written /etc/omarchy.conf.

PACMAN_PACKAGES=(
    discover
    flatpak
    obsidian
    nvim
    vlc
    qbittorrent
    gimp
    direnv
    zellij
    starship
    pnpm
    docker
    docker-compose
    ghostty
    telegram-desktop
    libreoffice-fresh
    wl-clipboard
    uv
    kdenlive
    audacity
    aws-cli-v2
    glab
    strata
    # Omarchy's kernel, beside linux-cachyos rather than instead of it: its
    # ZFS module is built by zfs-dkms, and linux-cachyos-zfs stays the
    # fallback that needs no build. ADR 0008. Omarchy's own migration for
    # this (1789325478.sh) ends on Limine and stays denied.
    linux-omarchy
    linux-omarchy-headers
    zfs-dkms
    # Copied to the ESP for the boot menu: lib/refind.sh, lib/boot-image.sh.
    memtest86+-efi
    # Builds the images systemd-boot starts (lib/boot-image.sh). ADR 0020.
    systemd-ukify
    # mise builds PHP from source with --enable-gd, and links it against
    # libgd. It came in with graphviz until Omarchy's GNOME removal took
    # graphviz on 7 December 2026 and every PHP build lost libgd.so.3.
    gd
    # tests/run.sh lints lib/, tests/, hardware/ and install.sh with this, and
    # skips that arm when it is absent -- which reads as a pass.
    shellcheck
)

# Removed with their now-unneeded dependencies. CachyOS tooling that does
# nothing under Omarchy, kept off the box one package at a time (ADR 0007).
# Not here, on purpose: cachyos-settings, which carries ntsync,
# game-performance and the zram config; cachyos-hooks, which writes os-release;
# cachyos-rate-mirrors.
UNWANTED_PACKAGES=(
    # mise links the dotfiles now. A chezmoi left installed would only offer
    # to apply a source tree that no longer exists. ADR 0011.
    chezmoi
    cachyos-hello
    cachyos-kernel-manager
    cachyos-packageinstaller
    octopi
    # config.fish no longer sources it; starship draws the prompt.
    cachyos-fish-config
    cachyos-micro-settings
    # Plymouth runs Omarchy's theme.
    cachyos-plymouth-bootanimation
    # omarchy-update owns the system upgrade. ADR 0003.
    cachy-update
    # Plasma, which the CachyOS install brings. Every account is on Omarchy
    # (CONTEXT.md). SDDM stays: it is Monarchy's greeter. With polkit-kde-agent
    # gone, a run with the Omarchy shell down needs a terminal (ADR 0015).
    plasma-desktop
    plasma-workspace
    plasma-browser-integration
    plasma-firewall
    plasma-integration
    plasma-nm
    plasma-pa
    plasma-systemmonitor
    plasma-thunderbolt
    plymouth-kcm
    powerdevil
    kdeplasma-addons
    kde-gtk-config
    kdeconnect
    kdegraphics-thumbnailers
    kinfocenter
    kio-admin
    kscreen
    kwallet-pam
    kwalletmanager
    libplasma
    bluedevil
    xdg-desktop-portal-kde
    xsettingsd
    polkit-kde-agent
    sddm-kcm
    ark
    dolphin
    ffmpegthumbs
    filelight
    gwenview
    haruna
    kate
    kcalc
    kdialog
    konsole
    spectacle
    phonon-qt6-vlc
    breeze-gtk
    char-white
    cachyos-kde-settings
    cachyos-wallpapers
    cachyos-emerald-kde-theme-git
    cachyos-iridescent-kde
    cachyos-nord-kde-theme-git
    cachyos-themes-sddm
)
# Came in as dependencies of the packages above and are wanted on their own.
# Marked explicit first, so -Rs leaves them. fish is the admin's login shell;
# eza, expac and tldr are in Omarchy's base set, and Omarchy's bash aliases
# call eza. bolt and ddcutil are in it too, and came in with Plasma.
UNWANTED_KEEP_DEPS=(
    fish
    eza
    expac
    tealdeer
    bolt
    ddcutil
)

AUR_PACKAGES=(
    bible-kjv
    cura-bin
    ddev-bin
    xmcl-launcher
    sanoid
    zotero-bin
)

# AUR packages for the Omarchy desktop whose PKGBUILD depends on the omarchy
# metapackage. That package is in packages.deny: it pulls limine,
# limine-mkinitcpio-hook, limine-snapper-sync and snapper. What these packages
# actually need is /usr/share/omarchy/shell, which the installed Omarchy
# package provides, so the AUR helper is told to assume omarchy at the overlay's own
# version.
# Installed after apply, because both halves need the overlay on disk.
# Empty since Files (folio) replaced flea in Omarchy 4.6.
OMARCHY_AUR_PACKAGES=()

# Omarchy owns these: the coding agents and gh as pacman packages (migration
# 1795441383, so github-cli and opencode must not be stripped), native
# Spotify, Discord and Zoom webapps, emacs-wayland + omarchy-emacs-theme,
# cursor-cli, Chrome via omarchy-install-browser. Do not reinstall the
# competing copies after apply. Keep this strip for boxes still converting
# from the pre-Monarchy package set.
OMARCHY_OWNED_PACMAN=(
    bun
    emacs
)
OMARCHY_OWNED_FLATPAKS=(
    com.discordapp.Discord
    com.spotify.Client
)
# Household set dropped these. uv replaced pipx. omarchy-emacs is Omarchy 3
# and does not follow Quattro palettes; omarchy-emacs-theme does. AUR zoom
# lost to the Omarchy Zoom webapp (zoommtg://).
RETIRED_PACMAN=(
    python-pipx
    omarchy-emacs
    zoom
)

# Already installed is the ordinary case and says nothing. What a reader
# wants from a package step is the handful that were not there a minute ago,
# and the summary collects exactly those.
#
# One transaction per manager, not one per package. Installing forty packages
# forty times over meant forty dependency resolutions, forty download batches
# and forty screens of pacman output for a step that is usually a no-op. The
# absent set is worked out first and handed over in a single call.

# True when the sync DB currently has this package. A name that exists only
# in [omarchy] is invisible on a first conversion: that repo is added later.
packages_in_sync_db() {
    pacman -Si "$1" &>/dev/null
}

# linux-omarchy has no packaged ZFS module, only zfs-dkms, and this runs before
# lib/zfs.sh installs the hooks that refuse a kernel without one. Installed
# anyway, it is a kernel whose initramfs cannot import the root pool, and
# ZFSBootMenu boots it by default. So it waits, like the update's hold
# (ADR 0008), until zfs-dkms is installed and builds for its series.
packages_drop_unbuildable_kernel() {
    local -n pkgs=$1
    local kernel=linux-omarchy max pkg
    local -a kept=()
    case " ${pkgs[*]} " in *" $kernel "*) ;; *) return 0 ;; esac
    max=$(monarchy_zfs_dkms_max)
    if [ -n "$max" ] && ! monarchy_kernel_beyond_zfs "$kernel" "$max"; then
        return 0
    fi
    for pkg in "${pkgs[@]}"; do
        case "$pkg" in "$kernel" | "$kernel-headers") ;; *) kept+=("$pkg") ;; esac
    done
    pkgs=("${kept[@]}")
    if [ -n "$max" ]; then
        monarchy_skipped "$kernel $(monarchy_repo_pkg_version "$kernel"): zfs-dkms builds up to $max; it waits for a zfs-dkms that builds for it"
    else
        monarchy_skipped "$kernel: zfs-dkms is not installed yet; the next run installs the kernel"
    fi
}

# paru when it is installed, yay when it is the only helper. Both on one box
# means two caches and two views of what the AUR has installed, so paru wins
# whenever it is there; yay is not a second choice to fall back to mid-run.
packages_aur_helper() {
    if command -v paru &> /dev/null; then
        echo paru
    elif command -v yay &> /dev/null; then
        echo yay
    else
        return 1
    fi
}

# Install from the AUR without a question. Each helper spells "no provider
# menu" differently, and --noconfirm answers neither: sanoid and sanoid-git
# both provide sanoid. yay also asks about diffs and clean builds.
packages_aur_install() {
    local helper
    helper=$(packages_aur_helper) || return 1
    case "$helper" in
        paru) paru -S --noconfirm --noprovides "$@" ;;
        yay) yay -S --noconfirm --provides=false --answerdiff None --answerclean None "$@" ;;
    esac
}

# Whether to leave installs until Omarchy's update has run. update-pre has just
# refreshed the sync DB, so installing now would be the partial upgrade the guard
# refuses, and the upgrade that clears it is a later step of the same run.
packages_wait_for_upgrade() {
    [ "${MONARCHY_RUN_OMARCHY_UPDATE:-0}" = 1 ] && [ -n "$(monarchy_pending_upgrades)" ]
}

# The packages packages_install left. Never stops the run: the overlay still has
# to be applied over whatever the upgrade landed.
packages_install_deferred() {
    [ "${#PACKAGES_DEFERRED[@]}" -gt 0 ] || return 0
    monarchy_step "Installing packages"
    if [ -n "$(monarchy_pending_upgrades)" ]; then
        monarchy_warn "upgrades are still pending, so these were not installed: ${PACKAGES_DEFERRED[*]}"
    elif monarchy_sudo pacman -S --needed --noconfirm "${PACKAGES_DEFERRED[@]}"; then
        monarchy_changed_many installed "pacman packages" "${PACKAGES_DEFERRED[@]}"
    else
        monarchy_warn "pacman could not install: ${PACKAGES_DEFERRED[*]}"
    fi
    PACKAGES_DEFERRED=()
}

# $1 is the box kind from monarchy_box_kind; a Monarchy box when omitted.
packages_install() {
    local kind=${1:-monarchy} pkg
    local -a missing=() unseen=()
    PACKAGES_DEFERRED=()

    for pkg in "${PACMAN_PACKAGES[@]}"; do
        pacman -Q "$pkg" &>/dev/null && continue
        if packages_in_sync_db "$pkg"; then
            missing+=("$pkg")
        else
            unseen+=("$pkg")
        fi
    done
    if [ "${#missing[@]}" -eq 0 ] && [ "${#unseen[@]}" -eq 0 ]; then
        monarchy_step "Installing packages" "up to date"
    else
        monarchy_step "Installing packages"
    fi
    # One unknown name fails the whole transaction, which is how a converting
    # box stops here on strata, linux-omarchy and linux-omarchy-headers.
    # Add the repo those live in, then refuse a partial upgrade before
    # installing anything. ADR 0008: this is still before the ZFS hooks.
    # On an omarchy-zfs box the fork's installer owns the [omarchy] block and
    # its order below [omarchy-zfs]; rewriting it would let upstream's
    # packages win over the fork's. A name no repo there has is left out.
    if [ "${#unseen[@]}" -gt 0 ] && [ "$kind" = omarchy-zfs ]; then
        monarchy_skipped "not in any repo on this box: ${unseen[*]}"
        unseen=()
    fi
    if [ "${#unseen[@]}" -gt 0 ]; then
        monarchy_load_channel
        monarchy_log "not in the sync DB yet: ${unseen[*]}. Adding the omarchy repo"
        monarchy_add_omarchy_repo
        packages_wait_for_upgrade || monarchy_refuse_partial_upgrade
        missing=()
        unseen=()
        for pkg in "${PACMAN_PACKAGES[@]}"; do
            pacman -Q "$pkg" &>/dev/null && continue
            if packages_in_sync_db "$pkg"; then
                missing+=("$pkg")
            else
                unseen+=("$pkg")
            fi
        done
        if [ "${#unseen[@]}" -gt 0 ]; then
            monarchy_die "still not in any sync DB: ${unseen[*]}"
        fi
    fi
    packages_drop_unbuildable_kernel missing
    if [ "${#missing[@]}" -gt 0 ] && packages_wait_for_upgrade; then
        PACKAGES_DEFERRED=("${missing[@]}")
        monarchy_log "after Omarchy's update: ${missing[*]}"
    elif [ "${#missing[@]}" -gt 0 ]; then
        monarchy_refuse_partial_upgrade
        monarchy_sudo pacman -S --noconfirm "${missing[@]}"
        monarchy_changed_many installed "pacman packages" "${missing[@]}"
    fi

    local helper
    if helper=$(packages_aur_helper); then
        missing=()
        for pkg in "${AUR_PACKAGES[@]}"; do
            "$helper" -Q "$pkg" &> /dev/null || missing+=("$pkg")
        done
        if [ "${#missing[@]}" -eq 0 ]; then
            monarchy_step "Building AUR packages" "up to date"
        else
            monarchy_step "Building AUR packages"
        fi
        if [ "${#missing[@]}" -gt 0 ]; then
            packages_aur_install "${missing[@]}"
            monarchy_changed_many installed "AUR packages" "${missing[@]}"
        fi
    else
        monarchy_step "Building AUR packages"
        monarchy_warn "neither paru nor yay found; AUR packages skipped"
    fi

    local -a unwanted=()
    for pkg in "${UNWANTED_PACKAGES[@]}"; do
        pacman -Q "$pkg" &> /dev/null && unwanted+=("$pkg")
    done
    if [ "${#unwanted[@]}" -eq 0 ]; then
        monarchy_step "Removing unwanted packages" "none installed"
    else
        monarchy_step "Removing unwanted packages"
    fi
    if [ "${#unwanted[@]}" -gt 0 ]; then
        local -a keep=()
        for pkg in "${UNWANTED_KEEP_DEPS[@]}"; do
            pacman -Qqd "$pkg" &> /dev/null && keep+=("$pkg")
        done
        [ "${#keep[@]}" -eq 0 ] \
            || monarchy_sudo pacman -D --asexplicit "${keep[@]}" >/dev/null
        monarchy_sudo pacman -Rs --noconfirm "${unwanted[@]}"
        monarchy_changed_many removed "unwanted packages" "${unwanted[@]}"
    fi

    # Curl-pipe grok used ~/.grok/bin and stole the `agent` name from Cursor.
    if [ -L "$HOME/.local/bin/grok" ]; then
        grok_target=$(readlink -f "$HOME/.local/bin/grok" 2>/dev/null || true)
        case "$grok_target" in
            */.grok/*)
                rm -f "$HOME/.local/bin/grok"
                monarchy_changed "removed the curl-pipe grok symlink"
                ;;
        esac
    fi
    if [ -L "$HOME/.local/bin/agent" ]; then
        agent_target=$(readlink -f "$HOME/.local/bin/agent" 2>/dev/null || true)
        case "$agent_target" in
            */.grok/*)
                rm -f "$HOME/.local/bin/agent"
                monarchy_changed "removed the grok-as-agent symlink"
                ;;
        esac
    fi
}

# Runs after apply, not with the rest of the packages: the version file and
# the shell QML both come from the overlay.
packages_install_omarchy_aur() {
    [ "${#OMARCHY_AUR_PACKAGES[@]}" -gt 0 ] || return 0
    if [ "${MONARCHY_NO_PACKAGES:-0}" = 1 ]; then
        monarchy_log "Omarchy AUR packages skipped (--no-packages)"
        return 0
    fi
    local helper
    if ! helper=$(packages_aur_helper); then
        monarchy_warn "neither paru nor yay found; Omarchy AUR packages skipped"
        return 0
    fi

    local version
    version=$(cat "$MONARCHY_PATH/version" 2>/dev/null || true)
    if [ -z "$version" ]; then
        monarchy_log "no $MONARCHY_PATH/version; Omarchy AUR packages skipped"
        return 0
    fi
    monarchy_step "Installing Omarchy's AUR packages"
    local pkg
    local -a missing=()
    for pkg in "${OMARCHY_AUR_PACKAGES[@]}"; do
        "$helper" -Q "$pkg" &> /dev/null || missing+=("$pkg")
    done
    [ "${#missing[@]}" -gt 0 ] || return 0
    # One transaction, then one retry each. These are AUR builds and this is
    # the step that fails: batching them meant a single unbuildable package
    # took the whole set down, where the old per-package loop installed
    # everything else and warned about the one. The batch keeps the common
    # case to one dependency resolution; the fallback keeps the bad case from
    # costing four packages instead of one.
    if packages_aur_install "${missing[@]}" --assume-installed "omarchy=$version"; then
        monarchy_changed_many installed "Omarchy AUR packages" "${missing[@]}"
        return 0
    fi
    monarchy_log "batch install failed; retrying ${#missing[@]} packages one at a time"
    local -a done_pkgs=()
    for pkg in "${missing[@]}"; do
        if packages_aur_install "$pkg" --assume-installed "omarchy=$version"; then
            done_pkgs+=("$pkg")
        else
            monarchy_warn "$helper -S $pkg failed"
        fi
    done
    monarchy_changed_many installed "Omarchy AUR packages" "${done_pkgs[@]}"
}

packages_strip_curl_pipe_cursor() {
    local target
    if [ -L "$HOME/.local/bin/cursor-agent" ]; then
        target=$(readlink -f "$HOME/.local/bin/cursor-agent" 2>/dev/null || true)
        case "$target" in
            */.local/share/cursor-agent/*)
                rm -f "$HOME/.local/bin/cursor-agent"
                rm -rf "$HOME/.local/share/cursor-agent"
                monarchy_changed "removed the curl-pipe cursor-agent"
                ;;
        esac
    fi
}

packages_strip_omarchy_owned() {
    local pkg
    local -a remove=()
    if [ ! -f /etc/omarchy.conf ]; then
        monarchy_log "leaving emacs/bun/spotify/discord/cursor-agent/pipx until Monarchy apply writes /etc/omarchy.conf"
        return 0
    fi

    for pkg in "${OMARCHY_OWNED_PACMAN[@]}"; do
        if monarchy_pkg_exactly "$pkg"; then
            remove+=("$pkg")
        fi
    done
    if [ "${#remove[@]}" -gt 0 ]; then
        monarchy_step "Handing packages over to Omarchy"
        if monarchy_sudo pacman -R --noconfirm "${remove[@]}"; then
            monarchy_changed_many removed "packages Omarchy now owns" "${remove[@]}"
        else
            monarchy_warn "pacman -R failed for ${remove[*]}"
        fi
    fi

    if command -v flatpak &> /dev/null; then
        for pkg in "${OMARCHY_OWNED_FLATPAKS[@]}"; do
            if flatpak list --app | grep -q "$pkg"; then
                if flatpak uninstall -y "$pkg" 2>/dev/null \
                    || monarchy_sudo flatpak uninstall -y "$pkg"; then
                    monarchy_changed "removed flatpak $pkg (Omarchy owns it)"
                else
                    monarchy_warn "flatpak uninstall failed for $pkg"
                fi
            fi
        done
    fi

    packages_strip_curl_pipe_cursor

    remove=()
    for pkg in "${RETIRED_PACMAN[@]}"; do
        if monarchy_pkg_exactly "$pkg"; then
            remove+=("$pkg")
        fi
    done
    if [ "${#remove[@]}" -gt 0 ]; then
        monarchy_step "Removing retired household packages"
        if monarchy_sudo pacman -R --noconfirm "${remove[@]}"; then
            monarchy_changed_many removed "retired household packages" "${remove[@]}"
        else
            monarchy_warn "pacman -R failed for ${remove[*]}"
        fi
    fi
    if [ -d "$HOME/.local/share/pipx/venvs" ] && \
        [ -n "$(ls -A "$HOME/.local/share/pipx/venvs" 2>/dev/null)" ]; then
        monarchy_log "leftover pipx venvs in $HOME/.local/share/pipx/venvs (not removing)"
    fi
}
