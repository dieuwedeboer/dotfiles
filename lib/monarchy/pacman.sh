# shellcheck shell=bash

# Official Omarchy packaging key. Recv + local-sign before the first
# `pacman -S omarchy-keyring`; SigLevel Required cannot install it otherwise.
MONARCHY_OMARCHY_KEY="${MONARCHY_OMARCHY_KEY:-40DFB630FF42BCFFB047046CF0134EE680CAC571}"
MONARCHY_OMARCHY_KEY_UID="${MONARCHY_OMARCHY_KEY_UID:-Omarchy <pkgs@omarchy.org>}"

monarchy_preserve_pacman_conf() {
    local conf=${MONARCHY_PACMAN_CONF:-/etc/pacman.conf}
    [ -f "$conf" ] || monarchy_die "missing $conf"
    grep -q '^\[cachyos\]' "$conf" || monarchy_die "$conf has no [cachyos] section"
    grep -q '^\[cachyos-v3\]' "$conf" || monarchy_die "$conf has no [cachyos-v3] section"

    local inc
    for inc in /etc/pacman.d/cachyos-v3-mirrorlist /etc/pacman.d/cachyos-mirrorlist /etc/pacman.d/mirrorlist; do
        [ -f "$inc" ] || monarchy_die "missing mirrorlist $inc"
        grep -Fq "$inc" "$conf" || monarchy_die "$conf does not Include $inc"
    done
    return 0
}

monarchy_refuse_archzfs() {
    local conf=${MONARCHY_PACMAN_CONF:-/etc/pacman.conf}
    grep -q '^\[archzfs\]' "$conf" && monarchy_die "[archzfs] is present in $conf"
    return 0
}

monarchy_refuse_omarchy_zfs_repo() {
    local conf=${MONARCHY_PACMAN_CONF:-/etc/pacman.conf}
    grep -q '^\[omarchy-zfs\]' "$conf" && monarchy_die "[omarchy-zfs] is present in $conf"
    return 0
}

# pacman -Sy refreshes every DB. Installing leaves after that without
# upgrading already-installed dependents is a partial upgrade: ffmpeg 9
# lands while chromaprint, vlc-plugin-ffmpeg, jellyfin-ffmpeg, gst-libav
# still need the old sonames. 'omarchy update' owns -Syu; see ADR 0003.
#
# Called from the `leaves` unit and from monarchy_install_packages, not from
# the `pacman` unit: it guards installing leaves, and on the `pacman` unit it
# ran before `packaging` could clear the pending upgrade. See monarchy_leaves_check.
monarchy_refuse_partial_upgrade() {
    local pending n
    pending=$(monarchy_pending_upgrades)
    [ -n "$pending" ] || return 0
    n=$(printf '%s\n' "$pending" | grep -c .)
    monarchy_die "pacman has $n pending upgrades. Run 'omarchy update' (or sudo pacman -Syu), then re-run install.sh. Installing Omarchy leaves against a refreshed DB pulls new ffmpeg/gstreamer without their dependents"
}

# Upgrades -Syu would make. What the hold leaves out is pending by design
# (ADR 0012), and pacman -Qu still lists it, marked [ignored].
monarchy_pending_upgrades() {
    pacman -Qu 2>/dev/null | grep -v ' \[ignored\]$' || true
}

monarchy_omarchy_key_present() {
    monarchy_sudo pacman-key --list-keys "$MONARCHY_OMARCHY_KEY" >/dev/null 2>&1
}

monarchy_omarchy_key_locally_signed() {
    local short
    short=$(printf '%s' "$MONARCHY_OMARCHY_KEY" | tail -c 16)
    monarchy_sudo gpg --homedir /etc/pacman.d/gnupg --no-permission-warning \
        --list-sigs --with-colons "$MONARCHY_OMARCHY_KEY" 2>/dev/null \
        | awk -F: -v s="$short" 'BEGIN { s=toupper(s) }
            $1=="sig" && toupper($5) != s { found=1 }
            END { exit !found }'
}

monarchy_omarchy_key_fpr() {
    monarchy_sudo gpg --homedir /etc/pacman.d/gnupg --no-permission-warning \
        --list-keys --with-colons "$MONARCHY_OMARCHY_KEY" 2>/dev/null \
        | awk -F: '$1=="fpr" { print $10; exit }'
}

monarchy_recv_omarchy_key() {
    local ks
    local -a servers=(
        keys.openpgp.org
        hkps://keys.openpgp.org
        keyserver.ubuntu.com
    )
    for ks in "${servers[@]}"; do
        monarchy_log "pacman-key --recv-keys from $ks"
        if monarchy_sudo pacman-key --recv-keys "$MONARCHY_OMARCHY_KEY" --keyserver "$ks"; then
            return 0
        fi
    done
    monarchy_die "could not download Omarchy packaging key $MONARCHY_OMARCHY_KEY"
}

monarchy_confirm_omarchy_key() {
    local reply
    if [ -n "${MONARCHY_TRUST_OMARCHY_KEY:-}" ]; then
        monarchy_log "MONARCHY_TRUST_OMARCHY_KEY set; signing without prompt"
        return 0
    fi
    echo >&2
    echo "Monarchy needs to locally sign the Omarchy packaging key:" >&2
    echo "  fingerprint: $MONARCHY_OMARCHY_KEY" >&2
    echo "  expected uid: $MONARCHY_OMARCHY_KEY_UID" >&2
    echo "This is a one-time trust. Later install.sh runs skip the prompt." >&2
    echo -n "Locally sign this key? [y/N] " >&2
    if [ -r /dev/tty ]; then
        read -r reply </dev/tty
    elif [ -t 0 ]; then
        read -r reply
    else
        monarchy_die "no TTY to confirm Omarchy key; re-run from a terminal or set MONARCHY_TRUST_OMARCHY_KEY=1"
    fi
    case "$reply" in
        y|Y|yes|YES) return 0 ;;
        *) monarchy_die "declined to trust Omarchy packaging key" ;;
    esac
}

monarchy_trust_omarchy_key() {
    command -v pacman-key >/dev/null 2>&1 || monarchy_die "pacman-key is missing"
    if monarchy_omarchy_key_present && monarchy_omarchy_key_locally_signed; then
        monarchy_trace "Omarchy packaging key already locally signed"
        return 0
    fi
    if ! monarchy_omarchy_key_present; then
        monarchy_recv_omarchy_key
    fi
    local fpr
    fpr=$(monarchy_omarchy_key_fpr)
    [ "$fpr" = "$MONARCHY_OMARCHY_KEY" ] \
        || monarchy_die "downloaded key fingerprint '$fpr' != $MONARCHY_OMARCHY_KEY"
    monarchy_sudo pacman-key --finger "$MONARCHY_OMARCHY_KEY" || true
    if monarchy_omarchy_key_locally_signed; then
        monarchy_log "Omarchy packaging key already locally signed"
        return 0
    fi
    monarchy_confirm_omarchy_key
    monarchy_log "pacman-key --lsign-key $MONARCHY_OMARCHY_KEY"
    monarchy_sudo pacman-key --lsign-key "$MONARCHY_OMARCHY_KEY" \
        || monarchy_die "pacman-key --lsign-key failed"
}

monarchy_install_omarchy_keyring() {
    if monarchy_pkg_installed omarchy-keyring; then
        monarchy_trace "omarchy-keyring already installed"
        return 0
    fi
    monarchy_log "pacman -Sy then install omarchy-keyring"
    monarchy_sudo pacman -Sy --noconfirm
    monarchy_sudo pacman -S --needed --noconfirm omarchy-keyring \
        || monarchy_die "omarchy-keyring install failed (is [omarchy] in pacman.conf?)"
    if [ -f /usr/share/pacman/keyrings/omarchy.gpg ]; then
        monarchy_sudo pacman-key --populate omarchy
    fi
}

monarchy_assert_omarchy_channel() {
    local conf=${MONARCHY_PACMAN_CONF:-/etc/pacman.conf}
    grep -qxF "Server = $MONARCHY_OMARCHY_SERVER/\$arch" "$conf" \
        || monarchy_die "[omarchy] in $conf is not $MONARCHY_OMARCHY_SERVER, the channel asked for. Run MONARCHY_OMARCHY_CHANNEL=$MONARCHY_OMARCHY_CHANNEL ./install.sh --only=pacman, then this again"
}

monarchy_add_omarchy_repo() {
    local conf=${MONARCHY_PACMAN_CONF:-/etc/pacman.conf}
    local bak=/etc/pacman.conf.monarchy.bak
    local begin='# BEGIN monarchy-omarchy'
    local end='# END monarchy-omarchy'
    local block

    monarchy_preserve_pacman_conf
    monarchy_refuse_archzfs
    monarchy_refuse_omarchy_zfs_repo

    if [ ! -f "$bak" ]; then
        monarchy_sudo cp -a "$conf" "$bak"
    fi

    # Recv+lsign before the package install: SigLevel Required cannot
    # fetch omarchy-keyring until this key is locally signed.
    monarchy_trust_omarchy_key

    block=$(
        cat <<EOF
$begin
[omarchy]
SigLevel = Required DatabaseOptional
Server = $MONARCHY_OMARCHY_SERVER/\$arch
$end
EOF
    )

    # First of all repositories, where Omarchy's own migration 1791403252
    # puts it (ADR 0007). pacman takes a name from the first repo that has
    # it, so CachyOS and Arch supply only what [omarchy] does not carry.
    local tmp
    tmp=$(mktemp)
    awk -v b="$begin" -v e="$end" -v block="$block" '
        $0==b { skip=1; next }
        $0==e { skip=0; drop_blank=1; next }
        skip { next }
        drop_blank && /^[[:space:]]*$/ { drop_blank=0; next }
        { drop_blank=0 }
        !placed && /^[[:space:]]*\[/ && $0 !~ /^[[:space:]]*\[options\]/ {
            print block; print ""; placed=1
        }
        { print }
        END { if (!placed) { print ""; print block } }
    ' "$conf" >"$tmp"
    if cmp -s "$tmp" "$conf"; then
        rm -f "$tmp"
        monarchy_trace "[omarchy] marker block already first"
    else
        monarchy_sudo install -m 644 "$tmp" "$conf"
        rm -f "$tmp"
        monarchy_log "placed [omarchy] marker block above every other repository"
    fi
    monarchy_preserve_pacman_conf
    monarchy_install_omarchy_keyring
}

# omarchy-hyprland-titlebars is built against one exact Hyprland. With
# [omarchy] first, Hyprland comes from [omarchy] too and the two agree, so the
# hold is normally empty. It still catches a library under Hyprland that only
# CachyOS carries moving ahead of what the plugin links (ADR 0007, ADR 0012).
MONARCHY_HOLD_BEGIN='# BEGIN monarchy-hold'
MONARCHY_HOLD_END='# END monarchy-hold'
MONARCHY_TITLEBARS_SO=${MONARCHY_TITLEBARS_SO:-/usr/lib/omarchy-hyprland-titlebars/titlebars.so}
# The plugin version found unloadable and removed, so it is not reinstalled.
MONARCHY_TITLEBARS_UNLOADABLE=${MONARCHY_TITLEBARS_UNLOADABLE:-/var/lib/monarchy/titlebars-unloadable}

# The Hyprland version [omarchy]'s plugin pins, or nothing.
monarchy_titlebars_hyprland_pin() {
    pacman -Si omarchy-hyprland-titlebars 2>/dev/null \
        | awk -F': ' '$1 ~ /^Depends On/ { print $2 }' \
        | tr ' ' '\n' \
        | sed -n 's/^hyprland=//p' \
        | head -1
}

# Whether the repo's Hyprland is not the one [omarchy]'s plugin pins.
monarchy_titlebars_pin_stale() {
    local pin repo
    pin=$(monarchy_titlebars_hyprland_pin)
    repo=$(monarchy_repo_pkg_version hyprland)
    [ -n "$pin" ] && [ -n "$repo" ] || return 1
    # A pin without a pkgrel matches any build of that version.
    case "$pin" in
        *-*) [ "$repo" != "$pin" ] ;;
        *) [ "${repo%-*}" != "$pin" ] ;;
    esac
}

monarchy_hyprland_hold_wanted() {
    monarchy_pkg_installed omarchy-hyprland-titlebars || return 1
    monarchy_titlebars_pin_stale
}

# The sonames the installed plugin links against, in pacman's spelling:
# libhyprgraphics.so.6 is libhyprgraphics.so=6-64. Its package does not declare
# them all, so a library upgrade can break it while the Hyprland pin still
# matches. That happened with hyprgraphics 0.8 on 14 December 2026.
monarchy_titlebars_needed_sonames() {
    monarchy_needed_sonames "$MONARCHY_TITLEBARS_SO"
}

monarchy_needed_sonames() {
    [ -r "$1" ] || return 0
    readelf -d "$1" 2>/dev/null \
        | sed -n 's/.*Shared library: \[\(.*\)\]$/\1/p' \
        | sed -n 's/^\(.*\.so\)\.\([0-9][0-9]*\)$/\1=\2-64/p'
}

# Whether the installed plugin links against a library this box no longer has.
# Hyprland then shows a load error at every login.
monarchy_titlebars_unloadable() {
    [ -r "$MONARCHY_TITLEBARS_SO" ] || return 1
    [[ $(ldd "$MONARCHY_TITLEBARS_SO" 2>/dev/null) == *"not found"* ]]
}

# Whether the repo still serves the plugin build already found unloadable.
monarchy_titlebars_known_unloadable() {
    [ -r "$MONARCHY_TITLEBARS_UNLOADABLE" ] || return 1
    [ "$(cat "$MONARCHY_TITLEBARS_UNLOADABLE")" = "$(monarchy_repo_pkg_version omarchy-hyprland-titlebars)" ]
}

# An unloadable plugin cannot be mended by a hold: what it needs is gone. It is
# removed, and its version recorded so it is not put back until [omarchy]
# ships another build.
monarchy_drop_unloadable_titlebars() {
    local version tmp
    monarchy_pkg_installed omarchy-hyprland-titlebars || return 0
    monarchy_titlebars_unloadable || return 0
    version=$(monarchy_installed_pkg_version omarchy-hyprland-titlebars)
    tmp=$(mktemp)
    printf '%s\n' "$version" >"$tmp"
    monarchy_sudo mkdir -p "$(dirname "$MONARCHY_TITLEBARS_UNLOADABLE")"
    monarchy_sudo install -m 644 "$tmp" "$MONARCHY_TITLEBARS_UNLOADABLE"
    rm -f "$tmp"
    monarchy_sudo pacman -R --noconfirm omarchy-hyprland-titlebars >/dev/null
    monarchy_changed "removed omarchy-hyprland-titlebars $version: it links a library this box no longer has; the next [omarchy] build goes back in"
}

# $1 with the hold block removed, then put back under [options] holding $2,
# a space-separated list of names, when $2 is not empty.
monarchy_pacman_conf_with_hold() {
    awk -v b="$MONARCHY_HOLD_BEGIN" -v e="$MONARCHY_HOLD_END" -v names="$2" '
        $0 == b { skip = 1; next }
        skip && $0 == e { skip = 0; next }
        skip { next }
        { print }
        names != "" && $0 == "[options]" { print b; print "IgnorePkg = " names; print e }
    ' "$1"
}

# What has to be held with Hyprland: the packages whose upgrade would take a
# library version from it, and those that need one only a newer Hyprland stack
# provides. Empty when nothing is held.
#
# The plugin is a second seed: an upgrade that drops a library its .so links
# against is held with what has to stay with it, even while the pin matches.
# The plugin itself is not held, so a rebuild from [omarchy] can still land.
monarchy_hyprland_hold_set() {
    monarchy_pkg_installed omarchy-hyprland-titlebars || return 0
    local tmp names="" more rc=0 hold_py
    # shellcheck disable=SC2154  # monarchy_lib_dir is set by common.sh
    hold_py="$monarchy_lib_dir/hold.py"
    tmp=$(mktemp -d)
    pacman -Qi >"$tmp/installed" || rc=1
    # Names no repo carries make -Si exit 1; the rest still print.
    # shellcheck disable=SC2046  # one name per word
    pacman -Si $(pacman -Qq) >"$tmp/repo" 2>/dev/null || true
    pacman -Qu >"$tmp/pending" 2>/dev/null || true
    if monarchy_hyprland_hold_wanted; then
        names=$(python3 -I "$hold_py" --installed "$tmp/installed" \
            --repo "$tmp/repo" --pending "$tmp/pending" hyprland) || rc=1
        [ -n "$names" ] || rc=1
    fi
    monarchy_titlebars_needed_sonames >"$tmp/needs"
    more=$(python3 -I "$hold_py" --installed "$tmp/installed" --repo "$tmp/repo" \
        --pending "$tmp/pending" --needs "$tmp/needs" omarchy-hyprland-titlebars) || rc=1
    rm -rf "$tmp"
    [ "$rc" = 0 ] || return 1
    printf '%s\n%s\n' "$names" "$more" \
        | { grep -vx -e '' -e omarchy-hyprland-titlebars || true; } | sort -u | paste -sd' ' -
}

# Whether any repo has something that provides $1. -dd: only the name is asked
# about, not whether what provides it would install.
monarchy_repo_offers() {
    pacman -Spdd --print-format '%n' "$1" >/dev/null 2>&1
}

# Upgrades that need a library version no repo here has, and what has to stay
# with them. [omarchy] builds against Omarchy's snapshot of Arch, so its build
# can want a library Arch has already moved on from; -Syu then refuses the
# whole upgrade. Released once [omarchy] rebuilds. ADR 0012.
monarchy_unmet_hold_set() {
    local tmp name so hold_py stuck="" names="" rc=0
    # shellcheck disable=SC2154  # monarchy_lib_dir is set by common.sh
    hold_py="$monarchy_lib_dir/hold.py"
    tmp=$(mktemp -d)
    pacman -Qu >"$tmp/pending" 2>/dev/null || true
    if [ ! -s "$tmp/pending" ]; then
        rm -rf "$tmp"
        return 0
    fi
    pacman -Qi >"$tmp/installed" || rc=1
    # shellcheck disable=SC2046  # one name per word
    pacman -Si $(pacman -Qq) >"$tmp/repo" 2>/dev/null || true
    python3 -I "$hold_py" --installed "$tmp/installed" --repo "$tmp/repo" \
        --pending "$tmp/pending" --unmet >"$tmp/unmet" || rc=1
    while read -r name so; do
        monarchy_repo_offers "$so" || stuck="$stuck $name"
    done <"$tmp/unmet"
    # shellcheck disable=SC2086  # one name per word
    for name in $(printf '%s\n' $stuck | sort -u); do
        names="$names $(python3 -I "$hold_py" --installed "$tmp/installed" \
            --repo "$tmp/repo" --pending "$tmp/pending" "$name" | paste -sd' ' -)" || rc=1
    done
    rm -rf "$tmp"
    [ "$rc" = 0 ] || return 1
    printf '%s\n' "$names" | xargs
}

# The Linux-Maximum of the installed zfs-dkms: the newest kernel series its
# module builds for.
monarchy_zfs_dkms_max() {
    local meta
    for meta in "${MONARCHY_ZFS_SRC:-/usr/src}"/zfs-*/META; do
        [ -f "$meta" ] || continue
        awk -F': *' '$1 == "Linux-Maximum" { print $2; exit }' "$meta"
        return 0
    done
}

# The Linux-Maximum of the zfs-dkms the coming -Syu installs, when the sync DB
# has a newer one than is on disk; otherwise the installed one. Judged by the
# installed one, a kernel held for zfs-dkms 2.4.4 sat out the very -Syu that
# brought 2.4.5, the hold was released after it, and the kernel was left
# pending for monarchy_refuse_partial_upgrade to stop the run on (18 December
# 2026). Releasing it first is still guarded: 00-zfs-kernel-guard.hook reads
# the same package from the cache inside the transaction. The download only
# happens when MONARCHY_FULL_UPGRADE_NEXT=1, which update-pre sets; any other
# caller reads the cache and falls back to the installed tree.
monarchy_zfs_dkms_incoming_max() {
    local installed repo ver dir pkg meta=""
    installed=$(pacman -Q zfs-dkms 2>/dev/null | awk '{print $2}')
    repo=$(monarchy_repo_pkg_version zfs-dkms)
    if [ -z "$installed" ] || [ -z "$repo" ] || [ "$(vercmp "$repo" "$installed")" -le 0 ]; then
        monarchy_zfs_dkms_max
        return 0
    fi
    if [ "${MONARCHY_FULL_UPGRADE_NEXT:-0}" = 1 ]; then
        monarchy_sudo pacman -Sw --noconfirm zfs-dkms >/dev/null 2>&1 \
            || monarchy_trace "could not download zfs-dkms $repo; judging the kernel hold by the installed one"
    fi
    ver=${repo#*:}
    ver=${ver%-*}
    while read -r dir; do
        [ -n "$dir" ] || continue
        pkg=$(find "$dir" -maxdepth 1 -name "zfs-dkms-${repo#*:}-*.pkg.tar.*" ! -name '*.sig' 2>/dev/null | sort -V | tail -1)
        [ -n "$pkg" ] || continue
        meta=$(bsdtar -xOf "$pkg" "usr/src/zfs-$ver/META" 2>/dev/null) && break
    done < <(pacman-conf CacheDir 2>/dev/null)
    if [ -n "$meta" ]; then
        printf '%s\n' "$meta" | awk -F': *' '$1 == "Linux-Maximum" { print $2; exit }'
    else
        monarchy_zfs_dkms_max
    fi
}

# Whether the repo's build of kernel $1 is a newer series than $2, the
# Linux-Maximum of zfs-dkms. The epoch goes first: 1:7.3 sorts below 7.2.
monarchy_kernel_beyond_zfs() {
    local repo series
    repo=$(monarchy_repo_pkg_version "$1")
    [ -n "$repo" ] || return 1
    repo=${repo#*:}
    series=$(printf '%s\n' "$repo" | cut -d. -f1,2)
    [ "$(printf '%s\n%s\n' "$series" "$2" | sort -V | tail -1)" != "$2" ]
}

# Kernels that would come up unable to import the root pool. A kernel with
# its own packaged module (<kernel>-zfs) is pinned to it by that package; one
# without depends on zfs-dkms, and is held while the repo's build of it is a
# newer series than zfs-dkms supports. 00-zfs-kernel-guard.hook would refuse
# the upgrade anyway, but it refuses the whole transaction; holding the one
# kernel lets everything else through. ADR 0008. Released by the first run
# after a zfs-dkms that supports the series is installed.
monarchy_zfs_kernel_hold_set() {
    local max kernel held=()
    max=$(monarchy_zfs_dkms_incoming_max)
    [ -n "$max" ] || return 0
    for kernel in $(pacman -Qqo /usr/lib/modules/*/vmlinuz 2>/dev/null | sort -u); do
        monarchy_pkg_installed "$kernel-zfs" && continue
        monarchy_kernel_beyond_zfs "$kernel" "$max" || continue
        held+=("$kernel")
        monarchy_pkg_installed "$kernel-headers" && held+=("$kernel-headers")
    done
    [ "${#held[@]}" -eq 0 ] || printf '%s\n' "${held[*]}"
}

monarchy_cached_pkg() {
    local dir pkg
    while read -r dir; do
        [ -n "$dir" ] || continue
        pkg=$(find "$dir" -maxdepth 1 -name "$1-$2-*.pkg.tar.*" ! -name '*.sig' 2>/dev/null | sort -V | tail -1)
        [ -z "$pkg" ] || { printf '%s\n' "$pkg"; return 0; }
    done < <(pacman-conf CacheDir 2>/dev/null)
}

monarchy_vulkan_radeon_hold_set() {
    local already=$1 so=${MONARCHY_VULKAN_RADEON_SO:-/usr/lib/libvulkan_radeon.so}
    local installed repo pkg tmp hold_py missing names="" rc=0
    monarchy_pkg_installed vulkan-radeon || return 0
    installed=$(monarchy_installed_pkg_version vulkan-radeon)
    repo=$(monarchy_repo_pkg_version vulkan-radeon)
    [ -n "$repo" ] && [ "$(vercmp "$repo" "$installed")" -gt 0 ] || return 0
    pkg=$(monarchy_cached_pkg vulkan-radeon "$repo")
    if [ -z "$pkg" ] && [ "${MONARCHY_FULL_UPGRADE_NEXT:-0}" = 1 ]; then
        monarchy_sudo pacman -Swdd --noconfirm vulkan-radeon >/dev/null 2>&1 || true
        pkg=$(monarchy_cached_pkg vulkan-radeon "$repo")
    fi
    if [ -z "$pkg" ]; then
        monarchy_trace "vulkan-radeon $repo is not in the package cache; its libraries were not checked"
        return 0
    fi
    # shellcheck disable=SC2154
    hold_py="$monarchy_lib_dir/hold.py"
    tmp=$(mktemp -d)
    bsdtar -xOf "$pkg" usr/lib/libvulkan_radeon.so >"$tmp/incoming.so" || rc=1
    monarchy_needed_sonames "$tmp/incoming.so" >"$tmp/incoming"
    monarchy_needed_sonames "$so" >"$tmp/needs"
    pacman -Qi >"$tmp/installed" || rc=1
    # shellcheck disable=SC2046
    pacman -Si $(pacman -Qq) >"$tmp/repo" 2>/dev/null || true
    pacman -Qu >"$tmp/pending" 2>/dev/null || true
    missing=$(python3 -I "$hold_py" --installed "$tmp/installed" --repo "$tmp/repo" \
        --pending "$tmp/pending" --needs "$tmp/incoming" --held "$already" --mismatched) || rc=1
    if [ "$rc" = 0 ] && [ -n "$missing" ]; then
        names=$(python3 -I "$hold_py" --installed "$tmp/installed" --repo "$tmp/repo" \
            --pending "$tmp/pending" --needs "$tmp/needs" vulkan-radeon) || rc=1
    fi
    rm -rf "$tmp"
    [ "$rc" = 0 ] || return 1
    printf '%s\n' "$names" | xargs
}

# Everything the hold block holds: Hyprland's set, upgrades no repo can
# satisfy, the Vulkan driver's, and the kernels'.
monarchy_hold_set() {
    local hypr kernels unmet vulkan
    unmet=$(monarchy_unmet_hold_set) || return 1
    hypr=$(monarchy_hyprland_hold_set) || return 1
    vulkan=$(monarchy_vulkan_radeon_hold_set "$hypr $unmet") || return 1
    kernels=$(monarchy_zfs_kernel_hold_set) || return 1
    printf '%s %s %s %s\n' "$hypr" "$unmet" "$vulkan" "$kernels" | xargs -n1 | awk 'NF && !seen[$0]++' | paste -sd' ' -
}

monarchy_apply_hyprland_hold() {
    local conf=${MONARCHY_PACMAN_CONF:-/etc/pacman.conf} names tmp
    grep -qx '\[options\]' "$conf" || monarchy_die "$conf has no [options] section"
    names=$(monarchy_hold_set) \
        || monarchy_die "could not work out what to hold; $conf left as it is"
    tmp=$(mktemp)
    monarchy_pacman_conf_with_hold "$conf" "$names" >"$tmp"
    if cmp -s "$tmp" "$conf"; then
        rm -f "$tmp"
        return 0
    fi
    monarchy_sudo install -m 644 "$tmp" "$conf"
    rm -f "$tmp"
    monarchy_preserve_pacman_conf
    if [ -n "$names" ]; then
        monarchy_changed "held $names (needs a library version no repository has or the hold keeps back, or the titlebars plugin's Hyprland; kernels: zfs-dkms supports up to $(monarchy_zfs_dkms_incoming_max))"
    else
        monarchy_changed "released the hold; nothing needs holding"
    fi
}

monarchy_assert_hyprland_hold() {
    local conf=${MONARCHY_PACMAN_CONF:-/etc/pacman.conf}
    local names
    names=$(monarchy_hold_set) \
        || monarchy_die "could not work out what to hold"
    monarchy_pacman_conf_with_hold "$conf" "$names" | cmp -s - "$conf" \
        || monarchy_die "the hold in $conf does not match what needs holding: $names"
}

monarchy_nvidia_keep_chwd() {
    if [ -x "$MONARCHY_SRC/install/hardware/nvidia.sh" ]; then
        :
    fi
    # Never invoked. Presence of the file is not a failure.
    true
}
