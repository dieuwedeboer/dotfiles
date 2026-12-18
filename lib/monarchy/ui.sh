# shellcheck shell=bash
# One voice for everything a run says, and the ledger it says it from.
# Sourced first, before common.sh: monarchy_log formats its stdout copy with
# the escapes set here.
#
# Output used to come in three voices -- `=== Section ===` banners from
# install.sh, bare sentences and two-space sub-lines from the household
# refresh, and timestamped monarchy_log lines from the units -- and nothing
# ever summarised. So the line that mattered scrolled past between two
# hundred that did not. That is how a bar widget switched off by hand came
# back on three updates running without anyone noticing.
#
# The ledger is the point. Three outcomes are worth a reader's attention once
# the run is over:
#
#   changed     something on this box is different now
#   left alone  monarchy saw a local decision and did not overrule it
#   warning     something did not work and the run carried on
#
# "Already correct" is the ordinary case and is deliberately not collected.
# It is what the detail lines are for, and what -v is for. A summary that
# lists everything is the scrolling problem again with a heading on it.

# Sourced from two places -- lib/monarchy.sh for a real run, common.sh so a
# test that pulls in one lib file still has a voice. Loading twice would reset
# the ledger mid-run, so it loads once.
[ -z "${MONARCHY_UI_LOADED:-}" ] || return 0
MONARCHY_UI_LOADED=1

# Colour when a person is watching, and never otherwise: the Omarchy menu
# wraps monarchy-update with no tty, and the durable log must not collect
# escape sequences.
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-dumb}" != dumb ]; then
    MONARCHY_UI_BOLD=$'\033[1m'
    MONARCHY_UI_DIM=$'\033[2m'
    MONARCHY_UI_YELLOW=$'\033[33m'
    MONARCHY_UI_RED=$'\033[31m'
    MONARCHY_UI_GREEN=$'\033[32m'
    MONARCHY_UI_OFF=$'\033[0m'
else
    MONARCHY_UI_BOLD=""
    MONARCHY_UI_DIM=""
    MONARCHY_UI_YELLOW=""
    MONARCHY_UI_RED=""
    MONARCHY_UI_GREEN=""
    MONARCHY_UI_OFF=""
fi

# The current theme's gum colours, as omarchy-launch-floating-terminal-with-
# presentation loads them, so the boxes and prompts below and upstream's own
# gum confirm all match the theme rather than gum's pink defaults.
MONARCHY_UI_GUM=0
if [ -n "$MONARCHY_UI_GREEN" ] && command -v gum >/dev/null 2>&1; then
    MONARCHY_UI_GUM=1
    if command -v omarchy-restart-gum >/dev/null 2>&1; then
        # shellcheck source=/dev/null
        source "$(command -v omarchy-restart-gum)" || true
    fi
fi

# Nerd Font icons on the section headings, where Omarchy's terminal font has
# them. The Linux console has no such glyphs.
MONARCHY_UI_ICONS=0
if [ -n "$MONARCHY_UI_GREEN" ] && [ "${TERM:-dumb}" != linux ]; then
    MONARCHY_UI_ICONS=1
fi

# Used by the files that print the section headings.
# shellcheck disable=SC2034
MONARCHY_UI_ICON_HOME=$'\uf015'
# shellcheck disable=SC2034
MONARCHY_UI_ICON_OMARCHY=$'\uf1b2'
# shellcheck disable=SC2034
MONARCHY_UI_ICON_MONARCHY=$'\U000f01a5'
# shellcheck disable=SC2034
MONARCHY_UI_ICON_FINISH=$'\uf11e'

# Rules, bars and the statistics card are drawn to this width. It is read
# once, before Hyprland has shrunk the update widget's floating terminal, so
# it is capped at 80: wider than the window wraps every line drawn to it.
MONARCHY_UI_WIDTH=$(tput cols 2>/dev/null || echo 80)
case "$MONARCHY_UI_WIDTH" in
    ''|*[!0-9]*) MONARCHY_UI_WIDTH=80 ;;
esac
[ "$MONARCHY_UI_WIDTH" -le 80 ] && [ "$MONARCHY_UI_WIDTH" -ge 40 ] || MONARCHY_UI_WIDTH=80

MONARCHY_UI_CHANGED=()
MONARCHY_UI_LEFT=()
MONARCHY_UI_SKIPPED=()
MONARCHY_UI_WARNED=()
MONARCHY_UI_FAILED=()
MONARCHY_UI_REBOOT=()
MONARCHY_UI_STARTED=${MONARCHY_UI_STARTED:-$SECONDS}
MONARCHY_UI_STEPS=0

# What is on the terminal's last line besides a finished line of output:
# "blink" while the welcome's cursor holds the screen, "bar" while a step's
# progress bar is being redrawn in place. Anything else this file prints
# closes it first, so neither ends up mid-line in someone else's output.
MONARCHY_UI_OPEN=""
MONARCHY_UI_BLINK_PID=""
MONARCHY_UI_BAR_NAME=""

monarchy_ui_flush() {
    case "$MONARCHY_UI_OPEN" in
        blink)
            if [ -n "$MONARCHY_UI_BLINK_PID" ]; then
                kill "$MONARCHY_UI_BLINK_PID" 2>/dev/null || true
                wait "$MONARCHY_UI_BLINK_PID" 2>/dev/null || true
            fi
            MONARCHY_UI_BLINK_PID=""
            printf '\0337 \0338\n\033[?25h'
            ;;
        bar) printf '\n' ;;
    esac
    MONARCHY_UI_OPEN=""
}

monarchy_ui_repeat() {
    local n=$1 ch=$2 out=""
    while [ "$n" -gt 0 ]; do
        out+=$ch
        n=$((n - 1))
    done
    printf '%s' "$out"
}

# A heading for a phase of the run, ruled to the width of the window: $1 the
# title, $2 an optional icon, $3 an optional note at the right of the rule.
# Blank line above, so phases separate without anything printing one by hand.
# The `==` marker is for a reader without colour.
monarchy_section() {
    monarchy_ui_flush
    local title=$1 icon=${2:-} note=${3:-} head tail fill
    if [ -z "$MONARCHY_UI_GREEN" ]; then
        printf '\n== %s%s\n' "$title" "${note:+  ($note)}"
        return 0
    fi
    head=" $title "
    [ -z "$icon" ] || [ "$MONARCHY_UI_ICONS" != 1 ] || head="$icon $title "
    tail=""
    [ -z "$note" ] || tail=" $note "
    fill=$((MONARCHY_UI_WIDTH - ${#head} - ${#tail}))
    [ "$fill" -ge 3 ] || { fill=3; tail=""; }
    printf '\n%s%s%s%s%s%s%s%s\n' \
        "$MONARCHY_UI_BOLD$MONARCHY_UI_GREEN" "$head" "$MONARCHY_UI_OFF$MONARCHY_UI_GREEN" \
        "$(monarchy_ui_repeat "$fill" ─)" "$MONARCHY_UI_OFF" \
        "$MONARCHY_UI_DIM" "$tail" "$MONARCHY_UI_OFF"
}

# --- the opening ------------------------------------------------------------

# Omarchy's update window opens on its own logo, drawn by omarchy-show-logo.
# This turns that logo into ours: the O and the wide m dissolve into M, o and
# n while ARCHY slides over to make room, and a crown drops onto the o. Then
# the welcome types itself out and its cursor blinks until the run has
# something to say, which is usually once the polkit dialog is answered.
#
# Only when someone is watching a terminal wide enough to hold it: a wrapped
# logo is worse than none, so a narrower window keeps whatever is on screen.
MONARCHY_UI_ART_HEAD=26
MONARCHY_UI_ART_NEW_HEAD=29

monarchy_banner() {
    local art="${BASH_SOURCE[0]%/*}/../../art/monarchy-banner.txt"
    local logo="${OMARCHY_PATH:-/usr/share/omarchy}/logo.txt"
    local width
    if [ -z "$MONARCHY_UI_GREEN" ] || [ "${VERBOSE:-0}" = 1 ] || [ ! -f "$art" ]; then
        printf '%sWelcome back, commander.%s\n' "$MONARCHY_UI_BOLD" "$MONARCHY_UI_OFF"
        return 0
    fi
    width=$(awk '{ if (length > w) w = length } END { print w + 0 }' "$art")
    printf '\033[?25l'
    if [ "$(tput cols 2>/dev/null || echo 0)" -ge "$width" ]; then
        if [ -f "$logo" ]; then
            monarchy_ui_morph "$logo" "$art" "$width"
        else
            clear
            printf '\n'
            monarchy_ui_draw_art "$art" 2
        fi
    fi
    printf '\n'
    monarchy_ui_type "Welcome back, commander."
    monarchy_ui_blink
}

# Line $1 of an array padded to $2 characters.
monarchy_ui_pad() {
    local s=$1 w=$2
    while [ "${#s}" -lt "$w" ]; do s+=" "; done
    printf '%s' "$s"
}

# The finished art at screen row $2, the crown in the theme's yellow.
monarchy_ui_draw_art() {
    local art=$1 top=$2 r=0 line out=""
    while IFS= read -r line; do
        if [ "$r" -le 1 ]; then
            line=$(monarchy_ui_pad "$line" 19)
            out+=$'\033['"$((top + r))"';1H'"$MONARCHY_UI_GREEN${line:0:10}$MONARCHY_UI_YELLOW${line:10:9}$MONARCHY_UI_GREEN${line:19}"$'\033[K'
        else
            out+=$'\033['"$((top + r))"';1H'"$MONARCHY_UI_GREEN$line"$'\033[K'
        fi
        r=$((r + 1))
    done <"$art"
    printf '%s%s\033[%d;1H' "$out" "$MONARCHY_UI_OFF" "$((top + r - 1))"
}

monarchy_ui_morph() {
    local logo=$1 art=$2 width=$3 top=2 rows r c f off t o n ch line out
    local -a old new thresholds
    local glitch=(░ ▒ ▓) flash=$'\033[1;97m'
    mapfile -t old <"$logo"
    mapfile -t new <"$art"
    rows=${#new[@]}
    for ((r = 0; r < rows; r++)); do
        old[r]=$(monarchy_ui_pad "${old[r]:-}" "$width")
        new[r]=$(monarchy_ui_pad "${new[r]}" "$width")
    done
    for ((r = 0; r < rows * MONARCHY_UI_ART_NEW_HEAD; r++)); do
        thresholds[r]=$((2 + RANDOM % 10))
    done

    # The same screen omarchy-show-logo leaves: a blank line, then the logo.
    clear
    printf '\n%s' "$MONARCHY_UI_GREEN"
    printf '%s\n' "${old[@]}"
    printf '%s' "$MONARCHY_UI_OFF"
    sleep 0.9

    for ((f = 0; f <= 15; f++)); do
        off=0
        [ "$f" -lt 4 ] || off=1
        [ "$f" -lt 6 ] || off=2
        [ "$f" -lt 8 ] || off=3
        out=""
        for ((r = 0; r < rows; r++)); do
            line=$MONARCHY_UI_GREEN
            for ((c = 0; c < MONARCHY_UI_ART_HEAD + off; c++)); do
                o=" "
                [ "$c" -ge "$MONARCHY_UI_ART_HEAD" ] || o=${old[r]:c:1}
                n=" "
                [ "$c" -ge "$MONARCHY_UI_ART_NEW_HEAD" ] || n=${new[r]:c:1}
                # The crown drops in afterwards.
                if [ "$r" -le 1 ] && [ "$c" -ge 10 ] && [ "$c" -le 18 ]; then n=" "; fi
                t=${thresholds[r * MONARCHY_UI_ART_NEW_HEAD + c]}
                if [ "$o" = "$n" ] || [ "$f" -ge $((t + 2)) ]; then
                    ch=$n
                elif [ "$f" -lt "$t" ]; then
                    ch=$o
                else
                    ch="$flash${glitch[(r + c + f) % 3]}$MONARCHY_UI_OFF$MONARCHY_UI_GREEN"
                fi
                line+=$ch
            done
            line+=${old[r]:MONARCHY_UI_ART_HEAD}
            out+=$'\033['"$((top + r))"';1H'"$line"$'\033[K'
        done
        printf '%s%s' "$out" "$MONARCHY_UI_OFF"
        sleep 0.05
    done
    sleep 0.25

    # The crown: its band lands on the top row, settles, and catches the light.
    printf '\033[%d;11H%s%s%s' "$top" "$MONARCHY_UI_YELLOW" "${new[1]:10:9}" "$MONARCHY_UI_OFF"
    sleep 0.08
    monarchy_ui_draw_art "$art" "$top"
    sleep 0.12
    printf '\033[%d;11H\033[1;93m%s\033[%d;11H%s%s' "$top" "${new[0]:10:9}" \
        "$((top + 1))" "${new[1]:10:9}" "$MONARCHY_UI_OFF"
    sleep 0.12
    monarchy_ui_draw_art "$art" "$top"
    sleep 0.35
}

monarchy_ui_type() {
    local s=$1 i
    for ((i = 0; i < ${#s}; i++)); do
        printf '%s%s█%s\b' "$MONARCHY_UI_BOLD" "${s:i:1}" "$MONARCHY_UI_OFF"
        case "${s:i:1}" in
            ,|.) sleep 0.22 ;;
            *) sleep "0.0$((3 + RANDOM % 5))" ;;
        esac
    done
}

# The cursor after the welcome, blinking in the background until the next
# thing this file prints. It stops by itself if the run dies under it.
monarchy_ui_blink() {
    local parent=$$
    (
        trap 'exit 0' TERM
        on=1
        while kill -0 "$parent" 2>/dev/null; do
            if [ "$on" = 1 ]; then
                printf '\0337%s█%s\0338' "$MONARCHY_UI_BOLD" "$MONARCHY_UI_OFF"
            else
                printf '\0337 \0338'
            fi
            on=$((1 - on))
            sleep 0.53
        done
    ) &
    MONARCHY_UI_BLINK_PID=$!
    MONARCHY_UI_OPEN=blink
}

# Dim lines straight after the welcome, once the run has its authorisation.
monarchy_ui_notice() {
    monarchy_ui_flush
    local line
    for line in "$@"; do
        printf '  %s%s%s\n' "$MONARCHY_UI_DIM" "$line" "$MONARCHY_UI_OFF"
    done
}

# --- steps ------------------------------------------------------------------

# One step within a phase: $1 what it is doing, $2 an optional dim note at
# the right edge -- the unit name --only takes, or "up to date".
monarchy_step() {
    monarchy_ui_flush
    local name=$1 note=${2:-} pad
    MONARCHY_UI_STEPS=$((MONARCHY_UI_STEPS + 1))
    if [ -z "$note" ]; then
        printf '  %s·%s %s\n' "$MONARCHY_UI_DIM" "$MONARCHY_UI_OFF" "$name"
        return 0
    fi
    pad=$((MONARCHY_UI_WIDTH - 4 - ${#name} - ${#note}))
    [ "$pad" -ge 2 ] || pad=2
    printf '  %s·%s %s%*s%s%s%s\n' "$MONARCHY_UI_DIM" "$MONARCHY_UI_OFF" "$name" \
        "$pad" "" "$MONARCHY_UI_DIM" "$note" "$MONARCHY_UI_OFF"
}

# A part of the step above it. $2 is "last" for the final one.
monarchy_substep() {
    monarchy_ui_flush
    local branch=├
    [ "${2:-}" != last ] || branch=└
    printf '      %s%s%s %s\n' "$MONARCHY_UI_DIM" "$branch" "$MONARCHY_UI_OFF" "$1"
}

# A line under a step, as monarchy_log_line prints it. $1 is the kind, which
# picks the mark and colour the statistics card uses for the same entry.
monarchy_ui_detail() {
    local kind=$1 text=$2 mark colour
    monarchy_ui_flush
    case "$kind" in
        changed) mark=+ colour=$MONARCHY_UI_GREEN ;;
        left) mark="~" colour=$MONARCHY_UI_BOLD ;;
        warning) mark="!" colour=$MONARCHY_UI_YELLOW ;;
        skipped) mark=– colour=$MONARCHY_UI_DIM ;;
        error) mark=✗ colour=$MONARCHY_UI_RED ;;
        *) printf '      %s%s%s\n' "$MONARCHY_UI_DIM" "$text" "$MONARCHY_UI_OFF"; return 0 ;;
    esac
    printf '      %s%s %s%s\n' "$colour" "$mark" "$text" "$MONARCHY_UI_OFF"
}

# Pac-Man eating his way along, as pacman's own bars draw him with ILoveCandy:
# $1 done of $2, $3 wide.
monarchy_ui_candy() {
    local done=$1 total=$2 width=${3:-30} eaten rest i dots="" mouth=c
    [ "$total" -gt 0 ] || total=1
    eaten=$((done * width / total))
    if [ "$done" -ge "$total" ]; then
        printf '%s[%s%s%s]%s' "$MONARCHY_UI_DIM" "$MONARCHY_UI_OFF$MONARCHY_UI_GREEN" \
            "$(monarchy_ui_repeat "$width" -)" "$MONARCHY_UI_OFF$MONARCHY_UI_DIM" "$MONARCHY_UI_OFF"
        return 0
    fi
    [ $((done % 2)) = 0 ] || mouth=C
    rest=$((width - eaten - 1))
    for ((i = 1; i <= rest; i++)); do
        if [ $((i % 3)) = 0 ]; then dots+=o; else dots+=" "; fi
    done
    printf '%s[%s%s%s%s%s%s%s]%s' "$MONARCHY_UI_DIM" "$MONARCHY_UI_OFF$MONARCHY_UI_GREEN" \
        "$(monarchy_ui_repeat "$eaten" -)" "$MONARCHY_UI_YELLOW" "$mouth" \
        "$MONARCHY_UI_OFF$MONARCHY_UI_DIM" "$dots" "" "$MONARCHY_UI_OFF"
}

# A step with a known number of items, drawn as the step line with a bar at
# its right edge and redrawn in place as items finish. Only for work whose
# own output is kept back: anything else printing mid-step would land on the
# bar's line. A detail line printed partway closes the line; the bar then
# carries on, without the name, on a line of its own.
#
#   monarchy_step_bar "Restoring agent skills" 0 5
#   ... monarchy_step_bar "Restoring agent skills" 3 5 ...
monarchy_step_bar() {
    local name=$1 done=$2 total=$3 count label pad
    count="$done/$total"
    if [ -z "$MONARCHY_UI_GREEN" ]; then
        [ "$done" -ne 0 ] || monarchy_step "$name" "$total to do"
        return 0
    fi
    if [ "$MONARCHY_UI_OPEN" != bar ]; then
        monarchy_ui_flush
        if [ "$MONARCHY_UI_BAR_NAME" != "$name" ]; then
            MONARCHY_UI_STEPS=$((MONARCHY_UI_STEPS + 1))
            MONARCHY_UI_BAR_NAME=$name
            MONARCHY_UI_BAR_LABEL="  $MONARCHY_UI_DIM·$MONARCHY_UI_OFF $name"
            MONARCHY_UI_BAR_LEAD=$((4 + ${#name}))
        else
            MONARCHY_UI_BAR_LABEL="      "
            MONARCHY_UI_BAR_LEAD=6
        fi
    fi
    pad=$((MONARCHY_UI_WIDTH - MONARCHY_UI_BAR_LEAD - 32 - 1 - ${#count}))
    [ "$pad" -ge 2 ] || pad=2
    label=$MONARCHY_UI_BAR_LABEL
    printf '\r%s%*s%s %s%s%s\033[K' "$label" "$pad" "" "$(monarchy_ui_candy "$done" "$total" 30)" \
        "$MONARCHY_UI_DIM" "$count" "$MONARCHY_UI_OFF"
    MONARCHY_UI_OPEN=bar
    if [ "$done" -ge "$total" ]; then
        monarchy_ui_flush
        MONARCHY_UI_BAR_NAME=""
    fi
}

# Elapsed for the step just finished, and only when it was slow enough to be
# worth wondering about. Under the threshold a run stays a clean column of
# step names rather than a column of near-zero timings.
MONARCHY_UI_SLOW_SECONDS=${MONARCHY_UI_SLOW_SECONDS:-5}

monarchy_step_took() {
    local seconds=$1
    [ "$seconds" -ge "$MONARCHY_UI_SLOW_SECONDS" ] || return 0
    monarchy_ui_flush
    printf '      %s%s%s\n' "$MONARCHY_UI_DIM" "$(monarchy_ui_duration "$seconds")" "$MONARCHY_UI_OFF"
}

monarchy_ui_duration() {
    local s=$1
    if [ "$s" -lt 60 ]; then
        printf '%ds' "$s"
    else
        printf '%dm %02ds' "$((s / 60))" "$((s % 60))"
    fi
}

# A long silent wait shown as a spinner, its output kept back unless it
# fails. Only for commands that never ask for anything: gum gives a spun
# command no terminal to read, so a password prompt there would hang unseen.
monarchy_spin() {
    local title=$1
    shift
    if [ "$MONARCHY_UI_GUM" = 1 ] && [ "${VERBOSE:-0}" != 1 ]; then
        # On stderr, which is where the spinner draws: a caller may be
        # returning a value on stdout, as monarchy_build_pkg does.
        gum spin --show-error --title "$title" -- "$@" >&2
    else
        "$@"
    fi
}

# --- the ledger -----------------------------------------------------------

# Something on this box is different because of this run.
monarchy_changed() {
    MONARCHY_UI_CHANGED+=("$*")
    MONARCHY_UI_KIND=changed monarchy_log "$*"
}

# The first few of a list, then a count. A summary bullet is a glance: eight
# package names tell a reader what happened, thirty-one tell them to scroll.
# The log line that goes with the change has every name.
MONARCHY_UI_SUMMARY_NAMES=${MONARCHY_UI_SUMMARY_NAMES:-6}

monarchy_ui_some() {
    local extra=0 out
    if [ "$#" -gt "$MONARCHY_UI_SUMMARY_NAMES" ]; then
        extra=$(($# - MONARCHY_UI_SUMMARY_NAMES))
        set -- "${@:1:MONARCHY_UI_SUMMARY_NAMES}"
    fi
    out=$(printf '%s, ' "$@")
    out=${out%, }
    if [ "$extra" -gt 0 ]; then
        printf '%s and %d more' "$out" "$extra"
    else
        printf '%s' "$out"
    fi
}

# One change covering many names: `monarchy_changed_many installed \
# "pacman packages" ripgrep fd ...` reads as
# "installed 12 pacman packages: ripgrep, fd, … and 6 more".
monarchy_changed_many() {
    local verb=$1 noun=$2
    shift 2
    [ "$#" -gt 0 ] || return 0
    MONARCHY_UI_CHANGED+=("$verb $# $noun: $(monarchy_ui_some "$@")")
    MONARCHY_UI_KIND=changed monarchy_log "$verb $# $noun: $*"
}

# Monarchy found a local decision and let it stand. This is the entry that
# exists because of the plugin bug: a thing monarchy deliberately did not do
# is an outcome, and silence made it indistinguishable from not looking.
monarchy_left_alone() {
    MONARCHY_UI_LEFT+=("$*")
    MONARCHY_UI_KIND=left monarchy_log "left alone: $*"
}

# Something this run did only takes effect after a reboot. Nothing reboots:
# the statistics card says so in yellow, above everything else, and the
# person picks the moment.
monarchy_reboot_needed() {
    local reason=$1 r
    for r in "${MONARCHY_UI_REBOOT[@]}"; do
        [ "$r" != "$reason" ] || return 0
    done
    MONARCHY_UI_REBOOT+=("$reason")
    monarchy_log "reboot needed: $reason"
}

# Warnings are collected by monarchy_log itself, from the `warning:` prefix
# nineteen call sites already used, so no caller has to remember two calls.
monarchy_warn() {
    monarchy_log "warning: $*"
}

# A leaf this run did not do. Later steps do not use it, so the run goes on.
# A step that something later needs is a warning or a stop, not a skip.
monarchy_skipped() {
    monarchy_log "skipped: $*"
}

monarchy_ui_note_warning() {
    case "$1" in
        error:*) MONARCHY_UI_FAILED+=("${1#error: }") ;;
        skipped:*) MONARCHY_UI_SKIPPED+=("${1#skipped: }") ;;
        *) MONARCHY_UI_WARNED+=("${1#warning: }") ;;
    esac
}

monarchy_ui_list() {
    local colour=$1 heading=$2 mark=$3
    shift 3
    [ "$#" -gt 0 ] || return 0
    printf '\n  %s%s (%d)%s\n' "$colour" "$heading" "$#" "$MONARCHY_UI_OFF"
    local line
    for line in "$@"; do
        printf '    %s%s%s %s\n' "$colour" "$mark" "$MONARCHY_UI_OFF" "$line"
    done
}

# Printed once, from an EXIT trap, so a run that dies partway still reports
# what it managed to change before it stopped. Guarded against running twice.
monarchy_summary() {
    [ "${MONARCHY_UI_SUMMARISED:-0}" = 0 ] || return 0
    MONARCHY_UI_SUMMARISED=1
    monarchy_ui_flush
    local body
    if [ "$MONARCHY_UI_GUM" = 1 ]; then
        # One card at the end, in the theme's border colour, never wider than
        # the window: border, padding and margin take ten of its columns.
        body=$(monarchy_summary_body | sed '1{/^$/d}; s/^  //')
        printf '\n'
        gum style --border rounded --padding "0 1" --margin "0 2" \
            --width "$((MONARCHY_UI_WIDTH - 6))" \
            "${MONARCHY_UI_BOLD}Statistics${MONARCHY_UI_OFF}" "" "$body" 2>/dev/null \
            || printf '%s\n' "$body"
        return 0
    fi
    monarchy_section "Statistics"
    monarchy_summary_body
}

monarchy_summary_body() {
    local elapsed=$((SECONDS - MONARCHY_UI_STARTED)) reason
    for reason in "${MONARCHY_UI_REBOOT[@]}"; do
        printf '\n  %sReboot needed: %s%s\n' "$MONARCHY_UI_YELLOW$MONARCHY_UI_BOLD" "$reason" "$MONARCHY_UI_OFF"
    done
    if [ "${#MONARCHY_UI_CHANGED[@]}" -eq 0 ] \
        && [ "${#MONARCHY_UI_LEFT[@]}" -eq 0 ] \
        && [ "${#MONARCHY_UI_SKIPPED[@]}" -eq 0 ] \
        && [ "${#MONARCHY_UI_WARNED[@]}" -eq 0 ] \
        && [ "${#MONARCHY_UI_FAILED[@]}" -eq 0 ]; then
        printf '\n  Nothing changed.\n'
    fi
    monarchy_ui_list "$MONARCHY_UI_GREEN" Changed + "${MONARCHY_UI_CHANGED[@]}"
    monarchy_ui_list "$MONARCHY_UI_BOLD" "Left alone" "~" "${MONARCHY_UI_LEFT[@]}"
    monarchy_ui_list "$MONARCHY_UI_DIM" Skipped – "${MONARCHY_UI_SKIPPED[@]}"
    monarchy_ui_list "$MONARCHY_UI_YELLOW" Warnings "!" "${MONARCHY_UI_WARNED[@]}"
    monarchy_ui_list "$MONARCHY_UI_RED" Stopped ✗ "${MONARCHY_UI_FAILED[@]}"

    if [ "${#MONARCHY_UI_LEFT[@]}" -gt 0 ]; then
        printf '\n  %sLeft alone is not a failure: monarchy seeds, it does not\n' "$MONARCHY_UI_DIM"
        printf '  switch anything back on that was switched off here.%s\n' "$MONARCHY_UI_OFF"
    fi

    if [ "${#MONARCHY_UI_SKIPPED[@]}" -gt 0 ]; then
        printf '\n  %sSkipped is a leaf: later steps do not use it.%s\n' \
            "$MONARCHY_UI_DIM" "$MONARCHY_UI_OFF"
    fi

    if [ "${#MONARCHY_UI_FAILED[@]}" -gt 0 ]; then
        printf '\n  %sStopped partway: later steps did not run.%s\n' "$MONARCHY_UI_RED" "$MONARCHY_UI_OFF"
    fi

    printf '\n  %s%d steps · %s%s\n' \
        "$MONARCHY_UI_DIM" "$MONARCHY_UI_STEPS" \
        "$(monarchy_ui_duration "$elapsed")" "$MONARCHY_UI_OFF"
}
