#!/bin/bash
# Installed to /usr/local/lib/monarchy/monarchy-agent by the overlay unit.
# Clicked from the notification monarchy-update raises when it stops partway
# or leaves something for a person to classify: opens the default coding
# agent with what happened and where to read up. With no default agent yet,
# --pick opens the agents panel and leaves the prompt on the clipboard.
#
#   monarchy-agent stopped <what the run reported>...
#   monarchy-agent classify <kind name>...

set -euo pipefail

mode=${1:?usage: monarchy-agent <stopped|classify> <item>...}
shift

log=${MONARCHY_LOG:-/var/log/monarchy-setup.log}
repo=$(readlink -f /usr/local/bin/monarchy-update 2>/dev/null || true)
repo=${repo%/install.sh}
[ -n "$repo" ] && [ -f "$repo/AGENTS.md" ] || repo="the Monarchy repository (where /usr/local/bin/monarchy-update points)"

items=""
for item in "$@"; do
    items+="  - $item"$'\n'
done

case "$mode" in
    stopped)
        prompt=$(
            cat <<PROMPT
monarchy-update stopped partway on this machine, and I want to know why and
how to get it finished.

What it reported:

${items:-  - (nothing; it exited without saying why)}
Its log is $log, newest last; Omarchy's part of the run is in
/tmp/omarchy-update.log. The code is in $repo: read AGENTS.md,
CODING_STANDARDS.md and CONTEXT.md there before anything else.

This machine boots from ZFS through ZFSBootMenu. Do not change the boot
chain, the pool, the kernel or pacman.conf without asking me first.

Tell me in plain words what went wrong, whether it is safe to keep using and
to reboot the machine as it is, and what will fix it. Ask before running
anything that needs root, then run it yourself once I say yes: do not hand me
commands to type.

You have no terminal to type a sudo password into, so sudo will fail. Root
goes through Omarchy's polkit dialog on my screen:

- One command: pkexec <command>, with its full path.
- Retrying the update: launch it in its own window, the way the Omarchy menu
  does, with
    omarchy-launch-floating-terminal-with-presentation omarchy-update
  or, when Omarchy's part already landed and only monarchy needs applying,
    omarchy-launch-floating-terminal-with-presentation omarchy-update --no-omarchy-update
  It asks for root once in that dialog and holds it for the whole run, and
  it already runs pacman -Syu itself: never run pacman -Syu separately first.
  It returns at once; follow $log until the run ends, then tell me whether
  it finished cleanly and whether a reboot is due.
PROMPT
        )
        ;;
    classify)
        prompt=$(
            cat <<PROMPT
monarchy-update finished, but left these unclassified because each one could
brick this ZFS machine ("brick" is defined in CONTEXT.md):

$items
Until they are classified, a binary is denied, a package is not installed,
and Omarchy's pending migrations wait. Nothing has run.

The code is in $repo: read AGENTS.md, CONTEXT.md and docs/adr/0017 there
first. Migrations are in /usr/share/omarchy/migrations/<name>, binaries in
/usr/share/omarchy/bin/<name>, the package list in
/usr/share/omarchy/install/omarchy-base.packages.

For each one, read it and recommend a row: migrations.allow or
migrations.deny, bin.deny or bin.wrap, packages.deny or packages.allow, each
under monarchy/ with a one-line reason in the style of the rows already
there. Explain each recommendation in plain words. Classifying is my call:
show me the rows and wait for my yes before editing anything, then tell me to
run monarchy-update again.
PROMPT
        )
        ;;
    *)
        echo "monarchy-agent: unknown mode $mode" >&2
        exit 2
        ;;
esac

exec omarchy-agent --pick --prompt "$prompt"
