# shellcheck shell=bash
# System76 Bonobo WS. The firmware pads DMI strings with trailing spaces,
# puts the board id "bonw9" in product_version (product_name is "Bonobo WS"),
# and reports product_family as "Not Applicable".

bonw9_dmi() {
    local file=/sys/class/dmi/id/$1 value
    if [ -r "$file" ]; then
        value=$(<"$file")
        value=${value%"${value##*[![:space:]]}"}
        printf '%s' "$value"
    fi
}

bonw9_detected() {
    local vendor
    [ "$(bonw9_dmi product_version)" = "bonw9" ] && return 0
    [ "$(bonw9_dmi product_name)" = "bonw9" ] && return 0

    vendor=$(bonw9_dmi sys_vendor)
    case "$vendor" in
        System76*|system76*) ;;
        *) return 1 ;;
    esac
    case "$(bonw9_dmi product_name) $(bonw9_dmi product_family)" in
        *Bonobo*|*bonobo*) return 0 ;;
    esac
    return 1
}
