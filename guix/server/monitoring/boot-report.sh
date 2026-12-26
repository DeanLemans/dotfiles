#!/bin/sh
# root, once at boot: waits for minecraft (max 6 min) + slowest monit check (2 min) > short server-status on tty1
# as user ∵ root must not run script user can write to
user=$1
port=$2

i=0
while ! ss -tln | grep -q ":$port " && [ "$i" -lt 72 ]; do
	sleep 5
	i=$((i + 1))
done
sleep 130

{
	echo
	echo "boot report $(date '+%F %R')"
	/run/privileged/bin/su -l "$user" -c '$HOME/.local/bin/server-status login'
	echo
	echo "enter = login"
} > /dev/tty1 2>&1
