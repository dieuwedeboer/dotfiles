#!/usr/bin/env bash
# Home-level agent config. ~/.agents is a real directory (mise dotfiles +
# skills CLI), not a symlink into this repo. Canonical instructions are
# ~/.agents/AGENTS.md; Claude and OpenCode link to it via mise dotfiles.

agents_materialize_home() {
    local src tmp
    if [ -L "$HOME/.agents" ]; then
        monarchy_changed "replaced the ~/.agents repo symlink with a directory"
        src=$(readlink -f "$HOME/.agents")
        tmp=$(mktemp -d)
        if [ -d "$src/skills" ]; then
            cp -a "$src/skills" "$tmp/skills"
        fi
        rm "$HOME/.agents"
        mkdir -p "$HOME/.agents"
        if [ -d "$tmp/skills" ]; then
            mv "$tmp/skills" "$HOME/.agents/skills"
        fi
        rm -rf "$tmp"
    fi
    mkdir -p "$HOME/.agents/skills"
}

# ~/.claude/skills is a real directory holding one link per skill in
# ~/.agents/skills, not one link to that directory. Omarchy's
# omarchy-agent-skills-link ends each skills dir with `ln -sfn -t "$dir"`, and
# -n refuses a dir that is a symlink: migration 1794988405 then stops every
# omarchy-update for good. The Monarchy overlay wraps the script around that;
# an omarchy-zfs box has no overlay (ADR 0018), so the layout has to suit the
# packaged script instead.
#
# Omarchy's own skills (links into */default/agents/skills/*) are left for
# its script to link into each harness itself. A real folder of the same name
# already in ~/.claude/skills is the account's own and wins.
agents_link_claude_skills() {
    local dir=$HOME/.claude/skills src=$HOME/.agents/skills entry name link n=0
    if [ -L "$dir" ]; then
        rm "$dir"
        monarchy_changed "replaced the ~/.claude/skills link with a directory of links"
    fi
    mkdir -p "$dir"
    for link in "$dir"/*; do
        [ -L "$link" ] || continue
        case "$(readlink "$link")" in
            "$src"/*) [ -e "$link" ] || rm "$link" ;;
        esac
    done
    for entry in "$src"/*; do
        [ -e "$entry" ] || continue
        name=${entry##*/}
        case "$(readlink "$entry" 2>/dev/null)" in
            */default/agents/skills/*) continue ;;
        esac
        link="$dir/$name"
        [ -e "$link" ] || [ -L "$link" ] && continue
        ln -s "$entry" "$link"
        n=$((n + 1))
    done
    [ "$n" -eq 0 ] || monarchy_changed "linked $n skills from ~/.agents/skills into ~/.claude/skills"
}

# Restore missing lock entries. skills experimental_install reads a project
# skills-lock.json, not ~/.agents/.skill-lock.json, so replay `skills add -g`.
agents_restore_skills() {
    local lock=$HOME/.agents/.skill-lock.json
    local step="Restoring agent skills"
    if [ ! -f "$lock" ]; then
        monarchy_step "$step"
        monarchy_skipped "no $lock; skill restore"
        return 0
    fi
    if ! command -v npx >/dev/null 2>&1; then
        monarchy_step "$step"
        monarchy_skipped "npx not found; skill restore (install node, re-run)"
        return 0
    fi

    monarchy_trace "restoring global skills from $lock"
    # The plan is captured before the loop rather than piped into it. A pipe
    # runs the loop in a subshell, where monarchy_changed appends to a copy of
    # the ledger that dies with it, and the summary loses every restore.
    local plan
    plan=$(python3 - "$lock" "$HOME/.agents/skills" <<'PY'
import json, sys
from pathlib import Path
lock = json.loads(Path(sys.argv[1]).read_text())
skills_root = Path(sys.argv[2])
by_source = {}
for name, entry in lock.get("skills", {}).items():
    if (skills_root / name / "SKILL.md").is_file():
        continue
    source = entry.get("source") or entry.get("sourceUrl")
    if not source:
        continue
    by_source.setdefault(source, []).append(name)
for source, names in sorted(by_source.items()):
    print(source + "\t" + " ".join(sorted(names)))
PY
)
    local total done=0 out
    local -a restored=() failed=()
    total=$(grep -c . <<<"$plan" || true)
    if [ "${total:-0}" -eq 0 ]; then
        monarchy_step "$step" "up to date"
        return 0
    fi
    monarchy_step_bar "$step" 0 "$total"
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        source=${line%%$'\t'*}
        names=${line#*$'\t'}
        # shellcheck disable=SC2086
        # A skill gone from its source fails the whole add, and under set -e
        # that ended the update before rEFInd, services or ZFS ran.
        # Its output is kept back so the bar can redraw in place; the log has
        # it when an add fails.
        # The ledger lines wait until the bar is finished, so it redraws on
        # one line rather than one per source.
        if ! out=$(npx --yes skills add "$source" -g -y --skill $names 2>&1); then
            monarchy_trace "$out"
            failed+=("could not restore skills from $source: $names. Drop any the source no longer has from $lock")
        else
            restored+=("restored skills from $source: $names")
        fi
        done=$((done + 1))
        monarchy_step_bar "$step" "$done" "$total"
    done <<<"$plan"
    for line in "${restored[@]}"; do monarchy_changed "$line"; done
    for line in "${failed[@]}"; do monarchy_warn "$line"; done
}

# The agent-browser skill in the lock drives a CLI it does not install. `mise
# use -g` writes the row into ~/.config/mise/config.toml, which mise owns and
# this repo does not track (see home/.config/mise/conf.d/10-ai-tools.toml).
agents_install_tools() {
    if ! command -v mise >/dev/null 2>&1; then
        monarchy_warn "mise not installed; agent-browser not installed"
        return 0
    fi
    if household_mise which agent-browser >/dev/null 2>&1; then
        monarchy_trace "agent-browser already installed through mise"
        return 0
    fi
    monarchy_log "mise use -g agent-browser@latest"
    if ! household_mise use -g agent-browser@latest >/dev/null; then
        monarchy_warn "mise use -g agent-browser@latest failed"
        return 0
    fi
    monarchy_changed "installed agent-browser through mise"
}
