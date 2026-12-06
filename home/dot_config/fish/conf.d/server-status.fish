# server: monit (guix/server/monitrc) prints its table on login when smth is not ok
if status is-interactive; and command -q monit
    set -l summary (monit summary 2>/dev/null)
    if string match -rq 'failed|Does not exist|Not monitored|Initializing' -- $summary
        printf '%s\n' $summary
    end
end
