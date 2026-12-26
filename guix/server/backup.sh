#!/bin/sh
# root, daily: btrbk snapshots > btrfs send > zstd > age (post-quantum) into /var/backups. private key only on main pc
# world, home + system are own tries ∴ broken one doesnt cost the others. last-success only when all worked
# fetch: server-backup-fetch on main pc
# restore: age -d -i ~/.config/age/backup.key f.age | zstd -d | btrfs receive <dir>
set -u
btrbk_conf=$1
recipient=$2
out=/var/backups
work=/var/lib/backup-work
keep=3 # files /kind
date=$(date +%F)

umask 077
mkdir -p /home/.snapshots /srv/.snapshots "$out" "$work" && chmod 755 "$out" || exit 1

failed=
fail() { # part, why
	echo "backup: $1 failed, $2" >&2
	failed="$failed $1"
}

mc=/etc/minecraft/mc
log=/srv/minecraft/purpur-server/logs/latest.log
# before save-off ∴ gets save-on even when save-off half failed
saving_off=1
save_on() {
	[ -z "$saving_off" ] || /bin/sh "$mc" cmd purpur save-on ||
		fail save-on "purpur saves nothing until: mc cmd purpur save-on"
	saving_off=
}
# half files would fill disk
clean() { rm -f "$work"/* "$out"/*.new; }
trap 'save_on; clean' EXIT
trap 'exit 1' HUP INT TERM
clean

# save-off + save-all flush before snapshot ∴ world is like after clean stop. "Saved the game" cant be faked in chat
# ⚠ plugins still write ∴ backpacks, graves + accounts are only as safe as power cut
save_world() {
	answer=$(/bin/sh "$mc" cmd purpur save-off 2>&1) || case $answer in
		*"isnt running"*)
			saving_off=
			return 0
			;;
		*)
			echo "backup: save-off: $answer" >&2
			return 1
			;;
	esac
	# timeout ∵ minecraft user owns log ∴ could be a fake one (fifo) that never ends
	before=$(timeout 5 wc -l "$log") || return 1
	before=${before%% *}
	/bin/sh "$mc" cmd purpur save-all flush || return 1
	waited=0
	until timeout 5 tail -n +$((before + 1)) "$log" | grep -q '^\[[0-9:]*\] \[Server thread/INFO\]: System chat: Saved the game$'; do
		if [ "$waited" -ge 300 ]; then
			echo "backup: purpur didnt say 'Saved the game' in 5 min" >&2
			return 1
		fi
		sleep 1
		waited=$((waited + 1))
	done
}

# $work/plain > zstd > age > $out, drops old ones
pack() { # name.type
	file=$out/${1%%.*}-$date.${1#*.}.zst.age
	zstd -q -f -o "$work/zst" "$work/plain" &&
		age -R "$recipient" -o "$file.new" "$work/zst" &&
		# encrypted ∴ may be readable, main pc fetches as server user
		chmod 644 "$file.new" &&
		mv "$file.new" "$file" || return 1
	ls -t "$out/${1%%.*}"-*.age | tail -n +$((keep + 1)) | while read -r old; do
		rm -f "$old"
	done
}
send() { # name, folder w/ its snapshots
	snapshot=$(ls -d "$2/$1".* | sort | tail -n 1)
	[ -n "$snapshot" ] && btrfs send -q -f "$work/plain" "$snapshot" && pack "$1.btrfs"
}

world=1
if ! save_world; then
	fail world "cant save it, no new backup"
	world=
elif ! btrbk -c "$btrbk_conf" run /srv/minecraft; then
	fail world "snapshot"
	world=
fi
save_on
[ -z "$world" ] || send world /srv/.snapshots || fail world "send"
clean

if btrbk -c "$btrbk_conf" run /home; then
	send home /home/.snapshots || fail home "send"
else
	fail home "snapshot"
fi
clean

# not on those subvolumes: keys, w/o them new machine gets new yggdrasil, i2p, lokinet, onion + ssh addresses
# restore: age -d ... | zstd -d | tar -x -C /
set --
for path in etc/yggdrasil-private.conf etc/ssh var/lib/i2pd var/lib/gmid var/lib/smolnet-tls var/lib/arti/state; do
	if [ -e "/$path" ]; then
		set -- "$@" "$path"
	else
		fail system "no /$path, rest of it is still saved"
	fi
done
# off by default or not there yet ∴ can be missing
for path in var/lib/lokinet var/lib/tildefriends var/lib/nostr var/lib/nncp var/lib/ipfs/config var/lib/navidrome/backup; do
	[ ! -e "/$path" ] || set -- "$@" "$path"
done
# 1 = file changed while reading, 2 = real error
{ tar -C / -cf "$work/plain" "$@" || [ "$?" -eq 1 ]; } && pack system.tar || fail system "tar"

[ -z "$failed" ] || {
	echo "backup: failed:$failed" >&2
	exit 1
}
touch "$out/last-success"
