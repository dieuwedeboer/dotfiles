#!/usr/bin/env bash
# Called from udev when intel-rapl shows up. energy_uj is 0400 because of
# PLATYPUS; this box is a single-user laptop, so wheel can read package
# and psys counters without root. Not wall power (see hardware/hp-zbook/apply.sh).
set -euo pipefail

for f in /sys/class/powercap/*/energy_uj; do
    chgrp wheel "$f" 2>/dev/null || continue
    chmod g+r "$f" 2>/dev/null || continue
done
