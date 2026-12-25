if status is-interactive
    complete -c dashboard -f -n __fish_use_subcommand -a top -d "processes (btop)"

    if test -x $HOME/.local/bin/server-status
        # full path ∵ config.fish sets PATH after this
        function dashboard -d "whats up w/ this server"
            $HOME/.local/bin/server-status $argv
        end

        # after greeting.fish ∴ this one wins. only login ∵ shell in nnn ETC doesnt need it again
        function fish_greeting
            status is-login; or return
            $HOME/.local/bin/server-status login
            echo "`dashboard` = all of it"
        end
    else
        function dashboard -d "whats up w/ my server"
            ssh -t server .local/bin/server-status $argv
        end
    end
end
