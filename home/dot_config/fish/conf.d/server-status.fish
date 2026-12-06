# server: monit (guix/server/monitrc) prints its table on login when smth is not ok.
# the monit cli refuses to talk to a root daemon as a normal user, its web page doesnt
if status is-interactive; and command -q curl
    set -l summary (curl -s -m 3 http://127.0.0.1:2812/_summary 2>/dev/null)
    if string match -rq 'failed|Does not exist|Not monitored|Initializing' -- $summary
        printf '%s\n' $summary
    end
end
