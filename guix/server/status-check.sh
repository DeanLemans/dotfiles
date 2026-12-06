#!/bin/sh
# runs as root from a shepherd timer. writes only whats broken to
# /var/lib/server-status/problems (empty = all fine), fish shows it on login
set -u
PATH=/run/current-system/profile/bin:/run/current-system/profile/sbin
dir=/var/lib/server-status
mkdir -p "$dir"
tmp="$dir/problems.new"
: > "$tmp"

problem() { echo "$(date '+%F %R') $*" >> "$tmp"; }

# disk health
for disk in $(smartctl --scan | cut -d' ' -f1); do
	smartctl -H "$disk" | grep -q PASSED || problem "smart: $disk not PASSED (smartctl -a $disk)"
done

# disk space
df -P / | awk 'NR == 2 && $5 + 0 >= 90 { print $5 }' | while read -r used; do
	problem "disk: / is $used full"
done

# services that should run
for service in ssh-daemon nftables yggdrasil ntpd elogind; do
	herd status "$service" 2>&1 | grep -q 'It is running\|It is started' \
		|| problem "service: $service not running (herd status $service)"
done
herd status | sed -n '/Failed to start:/,/^[A-Z]/s/^ *! */failed: /p' | while read -r line; do
	problem "service: $line"
done

# minecraft: velocity (public) + purpur (behind it) listening
for port in 25566 25565; do
	ss -tln | grep -q ":$port " || problem "minecraft: nothing listens on $port (mc start)"
done

# dns: both names must point at the real public ip, else dns-update failed.
# only checks dns, a real "can players join" test needs a machine outside the house
ip=$(curl -4 -fsS -m 20 https://ipv4.icanhazip.com | tr -d '[:space:]')
if [ -z "$ip" ]; then
	problem "dns: could not get the public ip (no internet?)"
else
	for name in de-deanste-dean-mc.v6.rocks de-deanste-dean-mc.duckdns.org; do
		getent ahostsv4 "$name" | awk '{ print $1 }' | grep -qx "$ip" \
			|| problem "dns: $name does not point at $ip (herd status dns-update)"
	done
fi

chmod 644 "$tmp"
mv "$tmp" "$dir/problems"
