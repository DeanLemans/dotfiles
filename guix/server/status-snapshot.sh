#!/bin/sh
# root, every 10 min (config.scm): server-status ($1) as the user minecraft (mc status needs it, the
# rest any user can read) into /run/server-status.txt, which smolnet.sh hands out (finger + the
# status page). a file ∵ mc status asks modrinth, not once per visitor. no colors, the page is text
set -eu
out=/run/server-status.txt
esc=$(printf '\033')
# newest check of any service, monit checks every 30 s (monitrc)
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
	s6-setuidgid minecraft /bin/sh "$1" 2>&1
} | sed "s/$esc\[[0-9;]*m//g" > "$out.new"
chmod 644 "$out.new"
mv "$out.new" "$out"
