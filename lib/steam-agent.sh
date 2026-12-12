#!/bin/bash
# Installed to /usr/local/lib/monarchy/steam-agent by lib/games.sh. Clicked
# from steam-watch's notification: opens the default coding agent with what
# went wrong and the method to follow. With no default agent yet, --pick
# opens the agents panel and leaves the prompt on the clipboard.

set -euo pipefail

issues=${1:?usage: steam-agent <issues-log>}
guide=/usr/local/share/monarchy/steam-library.md

lines=$(tail -n 40 "$issues" 2>/dev/null || true)

prompt=$(
    cat <<PROMPT
Steam on this machine hit a problem with the shared game library, and I want
it fixed so the games launch again.

These lines from my Steam logs set it off, newest last:

$lines

Read $guide first and follow it. It explains how the shared library works,
how to find what broke, and what you may change. Anything that needs root is
for whoever administers this machine. Tell me in plain words what was wrong
and what you did.
PROMPT
)

exec omarchy-agent --pick --prompt "$prompt"
