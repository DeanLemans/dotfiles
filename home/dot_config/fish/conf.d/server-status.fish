# server: whats broken (written by status-check.sh in guix/server), shown on login
if status is-interactive; and test -s /var/lib/server-status/problems
    set_color red
    cat /var/lib/server-status/problems
    set_color normal
end
