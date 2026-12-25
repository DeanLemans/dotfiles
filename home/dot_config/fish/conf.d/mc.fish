# server: tab completion of my scripts. conf.d ∵ on main mc = midnight commander
if status is-interactive; and test -x $HOME/.local/bin/mc
    complete -c mc -f
    complete -c mc -n __fish_use_subcommand -a start -d "velocity + purpur"
    complete -c mc -n __fish_use_subcommand -a stop -d "saves world, warns players"
    complete -c mc -n __fish_use_subcommand -a restart -d "loads files of last apply"
    complete -c mc -n __fish_use_subcommand -a status -d "whats running, plugins, updates"
    complete -c mc -n __fish_use_subcommand -a state -d "1 word: running, stopped ETC"
    complete -c mc -n __fish_use_subcommand -a cmd -d "run console command"
    complete -c mc -n __fish_use_subcommand -a console -d "log + type commands"
    complete -c mc -n __fish_use_subcommand -a log -d "follow log"
    complete -c mc -n "__fish_seen_subcommand_from state cmd console log; and not __fish_seen_subcommand_from purpur velocity" -a "purpur velocity"

    complete -c server-status -f
    complete -c server-status -n __fish_use_subcommand -a "networks protocols minecraft system" -d "only that group"
    complete -c server-status -n __fish_use_subcommand -a login -d "short dashboard"
    complete -c server-status -n __fish_use_subcommand -a top -d "processes (btop)"
    complete -c server-status -n __fish_use_subcommand -a problems -d "only whats broken"
    complete -c server-status -n __fish_use_subcommand -a public -d "whats on the status page"
    complete -c server-status -n __fish_use_subcommand -a herd -d "shepherd services"
    complete -c server-status -n __fish_use_subcommand -a log -d "follow log of service"
    complete -c server-status -n "__fish_seen_subcommand_from log" -a "(path change-extension '' (path basename /var/log/*.log))"
end
