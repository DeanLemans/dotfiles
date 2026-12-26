#!/bin/sh
# root, around every timer of config.scm: server-job <name> <limit> <command...>
# ok/failed > /var/log/server-<name>.status, server-status problems reads those > mail
# limit ∵ timer waits for hung job + would never run again
set -u
name=$1
limit=$2
shift 2
status=/var/log/server-$name.status
# shepherd gives services none ∴ every https failed: no mail, no dns-update
export SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt SSL_CERT_DIR=/etc/ssl/certs

# trigger also starts it next to running one. kernel drops lock when run dies
exec 9> "/run/server-job-$name.flock"
flock -n 9 || {
	echo "$name: still running"
	exit 0
}

# 9>&- ∵ smth the job leaves running would keep lock
timeout -k 60 "$limit" "$@" 9>&- &
job=$!
# stopped by shepherd ≠ failed. timeout has its own process group ∴ gets no signal by itself
trap 'kill "$job"; wait "$job"; exit 1' HUP INT TERM
wait "$job"
result=$?

if [ "$result" -eq 0 ]; then
	echo "ok $(date '+%F %R')" > "$status"
	exit 0
fi
[ "$result" -ne 124 ] || echo "$name: stopped, took longer than $limit" >&2
# keeps date of 1st failure ∵ alert.sh only mails line that stays same. touch ∵ monit checks if it still runs
if grep -qs '^failed' "$status"; then
	touch "$status"
else
	echo "failed since $(date '+%F %R'), why as root: herd status $name" > "$status"
fi
exit "$result"
