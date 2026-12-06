#!/bin/sh
# runs as root once at boot. waits until minecraft is up (slowest thing, or 6 min)
# + one monit cycle, then prints monits summary on tty1
PATH=/run/current-system/profile/bin:/run/current-system/profile/sbin
monit=$1

i=0
while ! ss -tln | grep -q ':25566 ' && [ "$i" -lt 72 ]; do
	sleep 5
	i=$((i + 1))
done
sleep 40

{
	echo
	echo "boot report $(date '+%F %R')"
	"$monit" -c /var/lib/monit/monitrc summary
	echo
} > /dev/tty1
