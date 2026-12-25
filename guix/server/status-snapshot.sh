#!/bin/sh
# root, every 10 min: server-status public > /run/server-status.txt for finger + status page, + 1 line of history for dashboard
# file ∵ mc status asks modrinth, not once /visitor. as minecraft ∵ mc status needs it
set -eu
out=/run/server-status.txt
esc=$(printf '\033')
# newest check of any service, monit checks every 30 s
last_check=$(curl -fsS -m 5 'http://127.0.0.1:2812/_status?format=xml' |
	grep -o '<collected_sec>[0-9]*' | sed 's/.*>//' | sort -n | tail -n 1) || last_check=
{
	echo "written $(date '+%F %T'), every 10 min"
	if [ -n "$last_check" ]; then
		echo "last monit check $(date -d "@$last_check" '+%F %T'), every 30 s"
	else
		echo "last monit check: monit not answering"
	fi
	echo
	s6-setuidgid minecraft /bin/sh "$1" public 2>&1
} | sed "s/$esc\[[0-9;]*m//g" > "$out.new"
chmod 644 "$out.new"
mv "$out.new" "$out"

# for dashboard: time, load of last 15 min, players, disk used + free in KiB. keeps ~8 days
history=/var/lib/server-history
read -r _ _ load _ < /proc/loadavg
players=$(sed -n 's/^minecraft .*players online: \([0-9][0-9]*\).*/\1/p' "$out")
disk=$(df -Pk / | sed -n '2s/^[^ ]* *[0-9]* *\([0-9]*\) *\([0-9]*\).*/\1 \2/p')
{
	tail -n 1150 "$history" 2> /dev/null || :
	echo "$(date +%s) $load ${players:-0} $disk"
} > "$history.new"
chmod 644 "$history.new"
mv "$history.new" "$history"
