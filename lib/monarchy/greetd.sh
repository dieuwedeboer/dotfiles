# shellcheck shell=bash
# Sourced into one shell by lib/monarchy.sh; common.sh state is in scope.
# shellcheck disable=SC2154
#
# Omarchy's greetd, one login screen per person (docs/plans/greetd.md). Each
# person in users.conf with a VT gets a greetd on it running Omarchy's greeter
# for them: greetd.service on VT 1, which is display-manager.service, and
# greetd@<vt>.service for the rest. Ctrl+Alt+F<vt> is the way between them.
#
# This is the default. /etc/monarchy/display-manager is a box's own choice:
# "sddm" keeps it on SDDM.

MONARCHY_DM_FILE="${MONARCHY_DM_FILE:-/etc/monarchy/display-manager}"
MONARCHY_GREETER_DIR="${MONARCHY_GREETER_DIR:-/usr/local/share/monarchy/greeter}"
MONARCHY_GREETD_DIR="${MONARCHY_GREETD_DIR:-/etc/greetd}"
MONARCHY_SPLASH="${MONARCHY_SPLASH:-/usr/share/omarchy/default/splash}"

monarchy_display_manager_setting() {
    local v=""
    [ -f "$MONARCHY_DM_FILE" ] && read -r v <"$MONARCHY_DM_FILE"
    case "$v" in
        greetd | sddm) printf '%s\n' "$v" ;;
    esac
}

# With no setting, a box where nobody has VT 1 stays on SDDM: greetd would
# have no login screen to show at boot, and refusing would stop the apply
# halfway.
monarchy_display_manager() {
    local v
    v=$(monarchy_display_manager_setting)
    if [ -n "$v" ]; then
        printf '%s\n' "$v"
    elif grep -q '^1 ' <<<"$(monarchy_user_vts 2>/dev/null)"; then
        echo greetd
    else
        echo sddm
    fi
}

# The name a person goes by: the first GECOS field, or the username.
monarchy_display_name() {
    local gecos
    gecos=$(getent passwd "$1" | cut -d: -f5 | cut -d, -f1)
    printf '%s\n' "${gecos:-$1}"
}

# "Ctrl+Alt+F1 <name> · F2 <name> · …" for every person with a VT, leaving out
# $1 when given.
monarchy_vt_legend() {
    local skip=${1:-} vt user out=""
    while read -r vt user; do
        [ "$user" = "$skip" ] && continue
        if [ -z "$out" ]; then
            out="Ctrl+Alt+F$vt $(monarchy_display_name "$user")"
        else
            out="$out · F$vt $(monarchy_display_name "$user")"
        fi
    done < <(monarchy_user_vts 2>/dev/null)
    printf '%s\n' "$out"
}

# Everyone with a login screen, as People.qml takes them.
monarchy_people_json() {
    local vt user
    while read -r vt user; do
        jq -cn --argjson vt "$vt" --arg user "$user" --arg name "$(monarchy_display_name "$user")" \
            '{vt: $vt, user: $user, name: $name}'
    done < <(monarchy_user_vts 2>/dev/null) | jq -cs .
}

# greetd's configuration for <vt> <user>. Never an initial_session: nobody is
# signed in without their password.
monarchy_greetd_toml() {
    local vt=$1 user=$2
    echo "# The login screen for one person on VT $vt, written by monarchy-update"
    echo "# from /etc/monarchy/users.conf: change that and run it again rather than"
    echo "# editing this file."
    echo
    echo "[terminal]"
    echo "vt = $vt"
    # Only VT 1 shows at boot. The others start their greeter once someone
    # switches to them.
    [ "$vt" = 1 ] || echo "switch = false"
    echo "text_mode = false"
    if [ -f /etc/pam.d/omarchy-login ]; then
        echo
        echo "[general]"
        echo "service = \"omarchy-login\""
    fi
    echo
    echo "[default_session]"
    echo "command = \"$MONARCHY_GREETER_DIR/greeter $user\""
    echo "user = \"greeter\""
}

monarchy_greetd_config_path() {
    if [ "$1" = 1 ]; then
        printf '%s\n' "$MONARCHY_GREETD_DIR/config.toml"
    else
        printf '%s\n' "$MONARCHY_GREETD_DIR/monarchy-vt$1.toml"
    fi
}

# Omarchy's greeter, with the person's name and the keys to everyone else's
# under the password field, at the boot splash's size. Omarchy's greeter
# script, its Hyprland config and its QML name each other by absolute path, so
# those are copied with the paths pointing here, and Splash.qml is copied for
# the names. The rest of ui/ is linked. Fails, writing nothing, if any path or
# anchor is no longer where it was.
# Builds the copy in $1, naming the folder it will run from, $2.
monarchy_build_greeter() {
    local out=$1 dest=${2:-$MONARCHY_GREETER_DIR} src=$MONARCHY_SPLASH f n people
    for f in greeter greeter.lua ui/greeter.qml ui/Splash.qml; do
        [ -f "$src/$f" ] || monarchy_die "missing $src/$f"
    done
    mkdir -p "$out/ui"

    n=$(grep -c "$src/greeter.lua" "$src/greeter")
    [ "$n" = 1 ] || monarchy_die "Omarchy's greeter names greeter.lua $n times, expected 1"
    # shellcheck disable=SC2016 # a literal $user
    n=$(grep -c '^export OMARCHY_GREETER_USER=\$user$' "$src/greeter")
    [ "$n" = 1 ] || monarchy_die "Omarchy's greeter no longer exports OMARCHY_GREETER_USER"
    people=$(monarchy_people_json)
    [ -n "$people" ] || monarchy_die "could not list who has a login screen"
    local script
    script=$(sed "s#$src/greeter.lua#$dest/greeter.lua#" "$src/greeter")
    # shellcheck disable=SC2016 # $user is the greeter script's, not ours
    {
        sed '/^export OMARCHY_GREETER_USER=\$user$/q' <<<"$script"
        echo
        echo "# Monarchy: everyone with a login screen, for ui/People.qml."
        printf 'export MONARCHY_PEOPLE=%q\n' "$people"
        echo "# The clock's language and format, which greetd does not pass on."
        echo 'set -a; [ ! -r /etc/locale.conf ] || . /etc/locale.conf; set +a'
        sed '1,/^export OMARCHY_GREETER_USER=\$user$/d' <<<"$script"
    } >"$out/greeter"
    chmod 755 "$out/greeter"

    n=$(grep -c "$src/ui/greeter.qml" "$src/greeter.lua")
    [ "$n" = 1 ] || monarchy_die "Omarchy's greeter.lua names greeter.qml $n times, expected 1"
    {
        sed "s#$src/ui/greeter.qml#$dest/ui/greeter.qml#" "$src/greeter.lua"
        cat "$MONARCHY_MISC/login/greeter-scale.lua"
    } >"$out/greeter.lua"

    # Drawn last in the window, under the field.
    for f in 'id: field' 'id: logo' 'id: mono' 'id: window'; do
        n=$(grep -c "^ *$f\$" "$src/ui/Splash.qml")
        [ "$n" = 1 ] || monarchy_die "Omarchy's Splash.qml has '$f' $n times, expected 1"
    done
    [ "$(tail -n 1 "$src/ui/Splash.qml")" = "}" ] || monarchy_die "Omarchy's Splash.qml does not end with its window"
    # Until omacom/omarchy#23702 ships. A second handler would be a QML error.
    local refocus=""
    if ! grep -q 'onActiveFocusChanged' "$src/ui/Splash.qml"; then
        n=$(grep -c '^    echoMode: TextInput.Password$' "$src/ui/Splash.qml")
        [ "$n" = 1 ] || monarchy_die "Omarchy's Splash.qml has its password input $n times, expected 1"
        refocus='    onActiveFocusChanged: if (!activeFocus \&\& window.visible) Qt.callLater(() => forceActiveFocus())'
    fi
    {
        sed '$d' "$src/ui/Splash.qml" | sed "${refocus:+s/^    echoMode: TextInput.Password\$/&\n$refocus/}"
        cat <<'QML'

  People {
    anchors.horizontalCenter: parent.horizontalCenter
    y: field.y + field.height + 40
    entries: JSON.parse(Quickshell.env("MONARCHY_PEOPLE") || "[]")
    user: window.shell.user
    color: window.colors.foreground
    accent: window.colors.accent
    fontFamily: mono.name
  }

  SystemClock {
    id: loginTime
    precision: SystemClock.Minutes
  }

  PixelClock {
    id: loginClock
    anchors.horizontalCenter: parent.horizontalCenter
    y: logo.y - height - 70
    unit: 5
    text: loginTime.date.toLocaleTimeString(Qt.locale(), Locale.ShortFormat).replace(/[^0-9:]/g, "")
    color: window.colors.accent
  }

  PixelText {
    anchors.horizontalCenter: parent.horizontalCenter
    y: loginClock.y - height - 24
    unit: 3
    text: Qt.locale().toString(loginTime.date, "dddd d MMMM")
    color: window.colors.foreground
    fontFamily: mono.name
  }
}
QML
    } >"$out/ui/Splash.qml"
    cp "$src/ui/greeter.qml" "$out/ui/greeter.qml"
    cp "$MONARCHY_MISC"/login/*.qml "$out/ui/"
    for f in "$src"/ui/*; do
        [ -e "$out/ui/$(basename "$f")" ] || ln -sfn "$f" "$out/ui/$(basename "$f")"
    done
}

monarchy_install_greeter() {
    local tmp
    tmp=$(mktemp -d)
    ( monarchy_build_greeter "$tmp/greeter" "$MONARCHY_GREETER_DIR" ) || {
        rm -rf "$tmp"
        monarchy_die "Monarchy's copy of Omarchy's greeter could not be built"
    }
    if [ -d "$MONARCHY_GREETER_DIR" ] && diff -r --no-dereference "$tmp/greeter" "$MONARCHY_GREETER_DIR" >/dev/null 2>&1; then
        rm -rf "$tmp"
        monarchy_trace "$MONARCHY_GREETER_DIR already current"
        return 0
    fi
    monarchy_sudo mkdir -p "$(dirname "$MONARCHY_GREETER_DIR")"
    monarchy_sudo rm -rf "$MONARCHY_GREETER_DIR.new"
    monarchy_sudo cp -a "$tmp/greeter" "$MONARCHY_GREETER_DIR.new"
    monarchy_sudo chown -R root:root "$MONARCHY_GREETER_DIR.new"
    monarchy_sudo chmod 755 "$MONARCHY_GREETER_DIR.new" "$MONARCHY_GREETER_DIR.new/ui"
    monarchy_sudo rm -rf "$MONARCHY_GREETER_DIR"
    monarchy_sudo mv "$MONARCHY_GREETER_DIR.new" "$MONARCHY_GREETER_DIR"
    rm -rf "$tmp"
    monarchy_changed "installed $MONARCHY_GREETER_DIR"
}

monarchy_install_greetd_configs() {
    local vt user path tmp vts
    vts=$(monarchy_user_vts)
    tmp=$(mktemp)
    while read -r vt user; do
        [ -n "$vt" ] || continue
        path=$(monarchy_greetd_config_path "$vt")
        monarchy_greetd_toml "$vt" "$user" >"$tmp"
        if monarchy_install_if_changed 644 "$tmp" "$path"; then
            monarchy_changed "wrote $path"
        fi
    done <<<"$vts"
    rm -f "$tmp"
    for vt in $(seq 2 "$MONARCHY_MAX_VT"); do
        grep -q "^$vt " <<<"$vts" && continue
        path=$(monarchy_greetd_config_path "$vt")
        [ -e "$path" ] || continue
        monarchy_write_to "$MONARCHY_GREETD_DIR" rm -f "$path"
        monarchy_changed "removed $path"
    done
    return 0
}

monarchy_install_sunshine_follow() {
    local row mode src dest changed=0 key=/var/lib/sunshine/credentials/cakey.pem
    monarchy_pkg_installed sunshine || return 0
    for row in \
        "755 $monarchy_lib_dir/sunshine-follow.sh /usr/local/lib/monarchy/sunshine-follow" \
        "644 $MONARCHY_MISC/sunshine/monarchy-sunshine-follow.service /etc/systemd/user/monarchy-sunshine-follow.service" \
        "644 $MONARCHY_MISC/sunshine/20-monarchy.conf /etc/systemd/user/app-dev.lizardbyte.app.Sunshine.service.d/20-monarchy.conf"; do
        read -r mode src dest <<<"$row"
        [ -f "$src" ] || monarchy_die "missing $src"
        monarchy_install_if_changed "$mode" "$src" "$dest" && changed=1
    done
    # Sunshine writes its key 0600, so in a folder people share it would start
    # only for whoever signed in first.
    if [ "$(monarchy_sudo stat -c %a "$key" 2>/dev/null)" = 600 ]; then
        monarchy_sudo chmod 640 "$key"
        monarchy_changed "let everyone sharing $key read it"
    fi
    command -v systemctl >/dev/null 2>&1 || return 0
    if [ "$(systemctl --global is-enabled monarchy-sunshine-follow.service 2>/dev/null)" != enabled ]; then
        monarchy_sudo systemctl --global enable \
            app-dev.lizardbyte.app.Sunshine.service monarchy-sunshine-follow.service
        changed=1
    fi
    [ "$changed" = 0 ] || monarchy_changed "Sunshine follows whoever is on screen, from each person's next login"
}

# Units take effect at the next boot. Nothing running is stopped, as
# Omarchy's own switch does it: this session keeps working until then.
monarchy_enable_greetd_units() {
    local vt vts unit="$MONARCHY_MISC/greetd/greetd@.service"
    [ -f "$unit" ] || monarchy_die "missing $unit"
    if monarchy_install_if_changed 644 "$unit" /etc/systemd/system/greetd@.service; then
        monarchy_changed "installed greetd@.service"
    fi
    local fallback="$MONARCHY_MISC/greetd/30-monarchy-fallback.conf"
    [ -f "$fallback" ] || monarchy_die "missing $fallback"
    monarchy_sudo mkdir -p /etc/systemd/system/greetd.service.d
    if monarchy_install_if_changed 644 "$fallback" /etc/systemd/system/greetd.service.d/30-monarchy-fallback.conf; then
        monarchy_changed "installed greetd.service's text-login fallback"
    fi
    command -v systemctl >/dev/null 2>&1 || return 0
    monarchy_sudo systemctl daemon-reload
    monarchy_sudo systemctl enable --force greetd.service
    vts=$(monarchy_user_vts 2>/dev/null)
    for vt in $(seq 2 "$MONARCHY_MAX_VT"); do
        if grep -q "^$vt " <<<"$vts"; then
            monarchy_sudo systemctl enable "greetd@$vt.service"
            # logind starts a text login on a VT it finds free when someone
            # switches to it, and that getty would stop this greetd.
            monarchy_sudo systemctl mask "autovt@tty$vt.service"
        else
            monarchy_sudo systemctl disable "greetd@$vt.service" >/dev/null 2>&1 || true
            monarchy_sudo systemctl unmask "autovt@tty$vt.service" >/dev/null 2>&1 || true
        fi
    done
    monarchy_sudo systemctl disable sddm.service monarchy-sddm-resume.service >/dev/null 2>&1 || true
}

# Back on SDDM: the greetd instances on VTs 2 to 5 would otherwise still start
# beside it at boot. SDDM's own enable takes display-manager.service back.
monarchy_drop_greetd_instances() {
    local vt
    [ -f /etc/systemd/system/greetd@.service ] || return 0
    command -v systemctl >/dev/null 2>&1 || return 0
    for vt in $(seq 2 "$MONARCHY_MAX_VT"); do
        if systemctl is-enabled --quiet "greetd@$vt.service" 2>/dev/null; then
            monarchy_sudo systemctl disable "greetd@$vt.service"
            monarchy_changed "disabled greetd@$vt.service (back on SDDM)"
        fi
        if [ "$(systemctl is-enabled "autovt@tty$vt.service" 2>/dev/null)" = masked ]; then
            monarchy_sudo systemctl unmask "autovt@tty$vt.service"
        fi
    done
}

monarchy_greetd_apply() {
    grep -q '^1 ' <<<"$(monarchy_user_vts)" \
        || monarchy_die "no account has VT 1 in $MONARCHY_USERS_CONF; the screen shown at boot would have nobody's login"
    monarchy_pkg_installed greetd || monarchy_die "greetd is not installed"
    monarchy_install_greeter
    monarchy_install_greetd_configs
    monarchy_enable_greetd_units
    monarchy_remove_plasmalogin
    monarchy_assert_greetd_runtime
    monarchy_log "greetd is the display manager from the next boot: $(monarchy_vt_legend)"
    systemctl is-active --quiet greetd.service \
        || monarchy_reboot_needed "greetd takes over the login screen"
}

monarchy_assert_greetd_runtime() {
    local vt user path vts
    vts=$(monarchy_user_vts 2>/dev/null)
    grep -q '^1 ' <<<"$vts" || monarchy_die "no account has VT 1"
    for path in greeter greeter.lua ui/greeter.qml; do
        [ -f "$MONARCHY_GREETER_DIR/$path" ] || monarchy_die "missing $MONARCHY_GREETER_DIR/$path"
    done
    while read -r vt user; do
        path=$(monarchy_greetd_config_path "$vt")
        [ -f "$path" ] || monarchy_die "missing $path"
        grep -qxF "command = \"$MONARCHY_GREETER_DIR/greeter $user\"" "$path" \
            || monarchy_die "$path does not start the greeter for VT $vt's account"
    done <<<"$vts"
    for path in "$MONARCHY_GREETD_DIR"/*.toml; do
        [ -f "$path" ] || continue
        grep -q '^\[initial_session\]' "$path" && monarchy_die "$path signs someone in without a password"
    done
    command -v systemctl >/dev/null 2>&1 || return 0
    [ "$(readlink -f /etc/systemd/system/display-manager.service)" = /usr/lib/systemd/system/greetd.service ] \
        || monarchy_die "display-manager.service is not greetd.service"
    while read -r vt user; do
        [ "$vt" = 1 ] && continue
        systemctl is-enabled "greetd@$vt.service" >/dev/null 2>&1 \
            || monarchy_die "greetd@$vt.service is not enabled"
    done <<<"$vts"
    return 0
}
