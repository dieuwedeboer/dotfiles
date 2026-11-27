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

MONARCHY_UI_CHANGED=()
MONARCHY_UI_LEFT=()
MONARCHY_UI_SKIPPED=()
MONARCHY_UI_WARNED=()
MONARCHY_UI_FAILED=()
MONARCHY_UI_STARTED=${MONARCHY_UI_STARTED:-$SECONDS}
MONARCHY_UI_STEPS=0

# A heading for a phase of the run. Blank line above, so phases separate
# without anything having to print one by hand. Green, as Omarchy's own update
# draws its phases; the `==` marker is for a reader without colour.
monarchy_section() {
    if [ -n "$MONARCHY_UI_GREEN" ]; then
        printf '\n%s%s%s%s\n' "$MONARCHY_UI_BOLD" "$MONARCHY_UI_GREEN" "$*" "$MONARCHY_UI_OFF"
    else
        printf '\n== %s\n' "$*"
    fi
}

# Omarchy's update opens on a cleared screen and its logo in green; this is
# the same opening with ours. Only when someone is watching a terminal wide
# enough to hold it: a wrapped logo is worse than none. The width is read
# once, before Hyprland has shrunk the update widget's floating terminal, so
# the banner has to fit that window (80 columns), not whatever was measured.
monarchy_banner() {
    local art="${BASH_SOURCE[0]%/*}/../../art/monarchy-banner.txt" width
    if [ -n "$MONARCHY_UI_GREEN" ] && [ "${VERBOSE:-0}" != 1 ] && [ -f "$art" ]; then
        width=$(awk '{ if (length > w) w = length } END { print w + 0 }' "$art")
        if [ "$(tput cols 2>/dev/null || echo 0)" -ge "$width" ]; then
            clear
            printf '%s' "$MONARCHY_UI_GREEN"
            cat "$art"
            printf '%s\n' "$MONARCHY_UI_OFF"
        fi
    fi
    printf '%sWelcome back, commander.%s\n' "$MONARCHY_UI_BOLD" "$MONARCHY_UI_OFF"
}

# One step within a phase. $1 name, $2 index, $3 total; the counter is
# omitted when there is no total, which is what the household refresh wants.
monarchy_step() {
    local name=$1 n=${2:-} total=${3:-}
    MONARCHY_UI_STEPS=$((MONARCHY_UI_STEPS + 1))
    if [ -n "$total" ]; then
        printf '  %s[%2d/%d]%s %s\n' \
            "$MONARCHY_UI_DIM" "$n" "$total" "$MONARCHY_UI_OFF" "$name"
    else
        printf '  %s\n' "$name"
    fi
}

# Elapsed for the step just finished, and only when it was slow enough to be
# worth wondering about. Under the threshold a run stays a clean column of
# step names rather than a column of near-zero timings.
MONARCHY_UI_SLOW_SECONDS=${MONARCHY_UI_SLOW_SECONDS:-5}

monarchy_step_took() {
    local seconds=$1
    [ "$seconds" -ge "$MONARCHY_UI_SLOW_SECONDS" ] || return 0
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
    monarchy_log "$*"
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
    monarchy_log "$verb $# $noun: $*"
}

# Monarchy found a local decision and let it stand. This is the entry that
# exists because of the plugin bug: a thing monarchy deliberately did not do
# is an outcome, and silence made it indistinguishable from not looking.
monarchy_left_alone() {
    MONARCHY_UI_LEFT+=("$*")
    monarchy_log "left alone: $*"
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
    local colour=$1 heading=$2
    shift 2
    [ "$#" -gt 0 ] || return 0
    printf '\n  %s%s (%d)%s\n' "$colour" "$heading" "$#" "$MONARCHY_UI_OFF"
    local line
    for line in "$@"; do
        printf '    %s·%s %s\n' "$MONARCHY_UI_DIM" "$MONARCHY_UI_OFF" "$line"
    done
}

# Printed once, from an EXIT trap, so a run that dies partway still reports
# what it managed to change before it stopped. Guarded against running twice.
monarchy_summary() {
    [ "${MONARCHY_UI_SUMMARISED:-0}" = 0 ] || return 0
    MONARCHY_UI_SUMMARISED=1
    local body
    if [ "$MONARCHY_UI_GUM" = 1 ]; then
        # One card at the end, in the theme's border colour. The body's own
        # leading blank lines are what the plain layout separates with.
        body=$(monarchy_summary_body | sed '1{/^$/d}; s/^  //')
        printf '\n'
        gum style --border rounded --padding "0 1" --margin "0 2" \
            "${MONARCHY_UI_BOLD}Summary${MONARCHY_UI_OFF}" "" "$body" 2>/dev/null \
            || printf '%s\n' "$body"
        return 0
    fi
    monarchy_section "Summary"
    monarchy_summary_body
}

monarchy_summary_body() {
    local elapsed=$((SECONDS - MONARCHY_UI_STARTED))
    if [ "${#MONARCHY_UI_CHANGED[@]}" -eq 0 ] \
        && [ "${#MONARCHY_UI_LEFT[@]}" -eq 0 ] \
        && [ "${#MONARCHY_UI_SKIPPED[@]}" -eq 0 ] \
        && [ "${#MONARCHY_UI_WARNED[@]}" -eq 0 ] \
        && [ "${#MONARCHY_UI_FAILED[@]}" -eq 0 ]; then
        printf '\n  Nothing changed.\n'
    fi
    monarchy_ui_list "$MONARCHY_UI_GREEN" Changed "${MONARCHY_UI_CHANGED[@]}"
    monarchy_ui_list "$MONARCHY_UI_BOLD" "Left alone" "${MONARCHY_UI_LEFT[@]}"
    monarchy_ui_list "$MONARCHY_UI_DIM" Skipped "${MONARCHY_UI_SKIPPED[@]}"
    monarchy_ui_list "$MONARCHY_UI_YELLOW" Warnings "${MONARCHY_UI_WARNED[@]}"
    monarchy_ui_list "$MONARCHY_UI_RED" Stopped "${MONARCHY_UI_FAILED[@]}"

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
