#!/bin/sh
# once, after the server-apply that made the user minecraft: moves the servers out of my home.
# delete this file after. snapshots /home first
# undo: mv both folders back, chown -R <user>:users them + /srv/minecraft, revert the commit, server-apply
# usage: sudo sh migrate-minecraft.sh <my user>
set -eu
PATH=/run/current-system/profile/bin:/run/current-system/profile/sbin
from=/home/${1:?usage: sudo sh migrate-minecraft.sh <my user>}
to=/home/minecraft

id minecraft > /dev/null
[ -f /etc/minecraft/mc ] || { echo "run server-apply first" >&2; exit 1; }
if pgrep -f -- '-jar (purpur|velocity)\.jar' > /dev/null; then
	echo "servers still running, stop them first: mc stop" >&2
	exit 1
fi
for dir in purpur-server velocity; do
	[ -f "$from/$dir/start.sh" ] || { echo "no $from/$dir/start.sh" >&2; exit 1; }
	[ ! -e "$to/$dir" ] || { echo "$to/$dir is already there" >&2; exit 1; }
done

btrfs subvolume snapshot -r /home /home/.before-minecraft-user
mkdir -p "$to"
mv "$from/purpur-server" "$from/velocity" "$to/"
chown -R minecraft:minecraft "$to"
chmod 750 "$to"
# not .snapshots: read only
chown minecraft:minecraft /srv/minecraft
find /srv/minecraft -mindepth 1 -maxdepth 1 ! -name .snapshots -exec chown -R minecraft:minecraft {} +

for service in diod mc-watch; do
	herd enable "$service"
	herd restart "$service"
done
echo "moved. now as yourself: mc apply, then mc start"
