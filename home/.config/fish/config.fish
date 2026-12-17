# hello there
function fish_greeting
    if not set -q ZELLIJ
        fastfetch
    else
        echo $(randverse) | sed -E 's/  +/:/g'
    end
end

# aliases (discouraged - not transparent)
alias vi nvim
alias e 'emacsclient -nw'

# abbreviations (encouraged)
abbr z 'zellij'
abbr drush 'ddev drush'

# fix common misspellings
abbr got git

# better prompt
starship init fish | source

# direnv
direnv hook fish | source

# composer
fish_add_path ~/.config/composer/vendor/bin

# local exports and overrides
source ~/.config/fish/local.fish
