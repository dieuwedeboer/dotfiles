#!/usr/bin/env bash
# The packaged omarchy-agent-skills-link with one line added: a skills dir
# that is itself a symlink is skipped. Its last step per dir is
# `ln -sfn -t "$dir"`, and -n refuses a dir that is a symlink: until
# 19 December 2026 the dotfiles pointed ~/.claude/skills at ~/.agents/skills,
# and any account may still. Under set -e it stopped there,
# leaving every dir after it unlinked, and omarchy-migrate stopped at
# migration 1794988405 for good. What the symlink points at gets its links on
# its own pass. If the loop this anchors on changes, it runs unchanged.
original="${MONARCHY_SRC:-/usr/share/omarchy}/bin/omarchy-agent-skills-link"
if [ ! -x "$original" ]; then
    echo "monarchy: missing $original" >&2
    exit 1
fi
# shellcheck disable=SC2016  # the loop's text, matched literally
anchor='for dir in "${dirs[@]}"; do'
if [ "$(grep -cxF "$anchor" "$original")" != 1 ]; then
    exec "$original" "$@"
fi
# shellcheck disable=SC2016
script=$(sed "s/^for dir in \"\${dirs\[@\]}\"; do\$/&\n  [[ -L \$dir ]] \&\& continue/" "$original")
exec bash -c "$script" omarchy-agent-skills-link "$@"
