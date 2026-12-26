#!/bin/sh
# root, every 10 min: server-status public > /run/server-status.txt for finger + status page, + 1 line of history for dashboard
# file ∵ mc status asks modrinth, not once /visitor. as minecraft ∵ mc status needs it
# + /run/trading-bot.txt, only for dashboard
set -eu
out=/run/server-status.txt
esc=$(printf '\033')
# newest check of any service, monit checks every 30 s
last_check=$(curl -fsS -m 5 'http://127.0.0.1:2812/_status?format=xml' |
	grep -o '<collected_sec>[0-9]*' | sed 's/.*>//' | sort -n | tail -n 1) || last_check=
page=$({
	echo "written $(date '+%F %T'), every 10 min"
	if [ -n "$last_check" ]; then
		echo "last monit check $(date -d "@$last_check" '+%F %T'), every 30 s"
	else
		echo "last monit check: monit not answering"
	fi
	echo
	s6-setuidgid minecraft /bin/sh "$1" public 2>&1
}) || {
	echo "status-snapshot: server-status public failed, old page stays: $page" >&2
	exit 1
}
printf '%s\n' "$page" | sed "s/$esc\[[0-9;]*m//g" > "$out.new"
chmod 644 "$out.new"
mv "$out.new" "$out"

# for dashboard: time, load of last 15 min, players, disk used + free in KiB, memory used in %, cpu temperature. keeps ~8 days
history=/var/lib/server-history
read -r _ _ load _ < /proc/loadavg
players=$(sed -n 's/^minecraft .*players online: \([0-9][0-9]*\).*/\1/p' "$out")
disk=$(df -Pk / | sed -n '2s/^[^ ]* *[0-9]* *\([0-9]*\) *\([0-9]*\).*/\1 \2/p')
memory=$(sed -n 's/^MemTotal: *\([0-9]*\).*/\1/p; s/^MemAvailable: *\([0-9]*\).*/\1/p' /proc/meminfo | {
	read -r total
	read -r free
	echo $(((total - free) * 100 / total))
})
sensor=$(grep -lx coretemp /sys/class/hwmon/*/name) || sensor=
temperature=$(cat "${sensor%name}temp1_input" 2> /dev/null) || temperature=0
{
	tail -n 1150 "$history" 2> /dev/null || :
	echo "$(date +%s) $load ${players:-0} $disk $memory $((temperature / 1000))"
} > "$history.new"
chmod 644 "$history.new"
mv "$history.new" "$history"

# only bot can read its home. ⚠ amounts ∴ never in $out, other users of server cant read it either
bot=/run/trading-bot.txt
page=$(s6-setuidgid trading-bot cat /home/trading-bot/*.txt) || page="  no status yet, bot runs every hour"
(umask 027 && printf '%s\n' "$page" > "$bot.new")
chgrp users "$bot.new"
mv "$bot.new" "$bot"
