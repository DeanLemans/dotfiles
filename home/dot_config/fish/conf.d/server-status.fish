# server: monit (guix/server/monitrc) prints its table on login when smth is not ok.
# "Not monitored" is fine: the services that are off on purpose
# the monit cli refuses to talk to a root daemon as a normal user, its socket (group monit) doesnt
if status is-interactive; and command -q curl
    set -l summary (curl -s -m 3 --unix-socket /run/monit.sock http://localhost/_summary 2>/dev/null)
    if string match -rq 'failed|Does not exist|Initializing' -- $summary
        printf '%s\n' $summary
    end
end
