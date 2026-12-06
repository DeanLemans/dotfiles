#!/bin/sh
# runs as root once at boot. waits until minecraft is up (slowest thing, or 6 min)
# + one monit cycle, then prints server-status on tty1.
# as the user: root must not run a script the user can write to
PATH=/run/current-system/profile/bin:/run/current-system/profile/sbin
user=$1
port=$2

i=0
while ! ss -tln | grep -q ":$port " && [ "$i" -lt 72 ]; do
	sleep 5
	i=$((i + 1))
done
sleep 40

{
	echo
	echo "boot report $(date '+%F %R')"
	/run/privileged/bin/su -l "$user" -c '$HOME/.local/bin/server-status'
	echo
} > /dev/tty1 2>&1
