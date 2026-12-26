#!/bin/sh
# root: board resets itself when watchdogd is silent for 2 min (kernel hangs, nobody there to press the button)
# $1 = name of the chip ∵ number of /dev/watchdog* can change per boot
# -x: stopping it (shutdown, reconfigure) turns timer off. log says if last boot was a reset
for folder in /sys/class/watchdog/*; do
	read -r name < "$folder/identity"
	[ "$name" != "$1" ] || exec watchdogd -n -x -T 120 -t 20 "/dev/${folder##*/}"
done
echo "watchdog: no $1 in /sys/class/watchdog" >&2
exit 1
