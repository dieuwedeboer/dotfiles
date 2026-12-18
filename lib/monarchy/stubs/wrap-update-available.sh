#!/usr/bin/env bash
# Overlay wrapper for omarchy-update-available, which the bar's stock
# omarchy.system-update widget runs to decide whether to show its icon, and
# whose click runs omarchy-update, which is monarchy-update here.
#
# Stock only knows about a new omarchy package. A run that stopped partway
# needs the same click, and stock cannot see that: on 18 December 2026 the
# overlay was left unapplied over a new package tree and the bar said Omarchy
# was up to date. So the icon also shows while either marker install.sh keeps
# is present:
#
#   apply-incomplete   Omarchy's update landed and monarchy was not applied
#                      over it (monarchy_mark_incomplete)
#   last-run-stopped   a monarchy-update or apply exited non-zero
#                      (monarchy_record_outcome)
#
# Both are cleared by a run that finishes. The output keeps stock's shape: one
# line per reason, exit 0 when there is any.
set -uo pipefail

packaged="${MONARCHY_SRC:-/usr/share/omarchy}/bin/omarchy-update-available"
state="${XDG_STATE_HOME:-$HOME/.local/state}/monarchy"

reasons=()
if [ -f "$state/apply-incomplete" ]; then
    reasons+=("monarchy not applied over Omarchy's update since $(cat "$state/apply-incomplete" 2>/dev/null)")
fi
if [ -f "$state/last-run-stopped" ]; then
    reasons+=("monarchy-update stopped partway: $(cat "$state/last-run-stopped" 2>/dev/null)")
fi

stock_rc=1
stock_out=""
if [ -x "$packaged" ]; then
    stock_out=$("$packaged" "$@")
    stock_rc=$?
fi

if [ "$stock_rc" -eq 0 ]; then
    printf '%s\n' "$stock_out"
fi
if [ "${#reasons[@]}" -gt 0 ]; then
    printf '%s\n' "${reasons[@]}"
    exit 0
fi
if [ "$stock_rc" -ne 0 ] && [ -n "$stock_out" ]; then
    printf '%s\n' "$stock_out"
fi
exit "$stock_rc"
