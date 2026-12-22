#!/usr/bin/env bash
# HP's firmware sets a second long-term CPU power limit, in the memory-mapped
# RAPL registers, below the processor's rated power: 10 W on the 14u G6, whose
# i7-8665U is rated 15 W. The lower limit wins, and holds a load on every core
# to under 1.8 GHz at 64 degrees. This raises it to the rating the processor
# reports for itself, and never lowers it. Run at boot, after sleep and when
# the charger comes or goes, any of which may bring the firmware's value back.
set -euo pipefail

zone=/sys/class/powercap/intel-rapl-mmio:0
for name in "$zone"/constraint_*_name; do
    [ -r "$name" ] && [ "$(cat "$name")" = long_term ] || continue
    limit=${name%_name}_power_limit_uw
    rated=$(cat "${name%_name}_max_power_uw" 2>/dev/null || echo 0)
    now=$(cat "$limit")
    [ "$rated" -gt 0 ] && [ "$now" -lt "$rated" ] || continue
    echo "$rated" >"$limit"
    echo "raised the long-term CPU power limit from $((now / 1000000)) W to $((rated / 1000000)) W"
done
