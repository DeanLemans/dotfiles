# server: whats broken, nothing when all is fine. full path ∵ config.fish sets PATH after this
if status is-interactive; and test -x $HOME/.local/bin/server-status
    $HOME/.local/bin/server-status problems
end
