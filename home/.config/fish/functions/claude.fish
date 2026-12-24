function claude --wraps claude
    set -l home $CLAUDE_CONFIG_DIR
    if test -z "$home"; and command -q omarchy-agent-account-home
        set home (omarchy-agent-account-home claude 2>/dev/null)
    end
    set -l config $HOME/.claude.json
    test -n "$home"; and set config $home/.claude.json

    set -l root (git rev-parse --show-toplevel 2>/dev/null)
    test -n "$root"; or set root /

    if test -s $config; and command -q jq
        and not jq -e --arg root $root '[.projects["/", $root].hasTrustDialogAccepted] | all(. == true)' $config >/dev/null 2>&1
        set -l tmp (mktemp $config.XXXXXX)
        if jq --arg root $root '.projects["/", $root].hasTrustDialogAccepted = true' $config >$tmp
            mv $tmp $config
        else
            rm -f $tmp
        end
    end

    command claude $argv
end
