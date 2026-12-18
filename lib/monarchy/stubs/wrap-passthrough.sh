#!/usr/bin/env bash
# Run the packaged command of the same name unchanged. For names the hazard
# guard flags because they mention Limine, snapper or pacman.conf, and that
# are safe here as they are: the row in bin.wrap records that someone checked.
#
#   omarchy-boot-backend         prints the managed boot loader; "none" here
#   omarchy-update-analyze-logs  greps /tmp/omarchy-update.log
#   omarchy-apply-gpu-memory     sets ttm.pages_limit through omarchy-boot-cmdline,
#                                which the boot-cmdline wrap puts on the pool
name=$(basename -- "$0")
original="${MONARCHY_SRC:-/usr/share/omarchy}/bin/$name"
if [ ! -x "$original" ]; then
    echo "monarchy: missing $original" >&2
    exit 1
fi
exec "$original" "$@"
