#!/bin/sh
# root, daily: btrbk snapshots > btrfs send > zstd > age (post-quantum) into /var/backups. private key only on main pc
# fetch: scp -r <user>@<server>:/var/backups/ .
# restore: age -d -i ~/.config/age/backup.key f.age | zstd -d | btrfs receive <dir>
set -eu
btrbk_conf=$1
recipient=$2
out=/var/backups
work=/var/lib/backup-work
keep=3 # files /subvolume

umask 077
mkdir -p /home/.snapshots /srv/.snapshots "$out" "$work"
chmod 755 "$out"

# save-off + save-all flush before snapshot ∴ world is like after clean stop. "Saved the game" cant be faked in chat
# ⚠ plugins still write ∴ backpacks, graves + accounts are only as safe as power cut
mc=/etc/minecraft/mc
log=/srv/minecraft/purpur-server/logs/latest.log
# before save-off ∴ gets save-on even when save-off half failed
saving_off=1
save_on() {
	[ -z "$saving_off" ] || /bin/sh "$mc" cmd purpur save-on ||
		echo "backup: save-on failed, purpur saves nothing until: mc cmd purpur save-on" >&2
	saving_off=
}
trap save_on EXIT
trap 'exit 1' HUP INT TERM
if answer=$(/bin/sh "$mc" cmd purpur save-off 2>&1); then
	before=$(wc -l < "$log")
	/bin/sh "$mc" cmd purpur save-all flush
	waited=0
	until tail -n +$((before + 1)) "$log" | grep -q '^\[[0-9:]*\] \[Server thread/INFO\]: Saved the game$'; do
		if [ "$waited" -ge 300 ]; then
			echo "backup: purpur didnt say 'Saved the game' in 5 min, no backup" >&2
			exit 1
		fi
		sleep 1
		waited=$((waited + 1))
	done
else
	case $answer in
		*"isnt running"*) saving_off= ;;
		*)
			echo "backup: save-off failed, no backup: $answer" >&2
			exit 1
			;;
	esac
fi

btrbk -c "$btrbk_conf" run
save_on

date=$(date +%F)
for entry in home:/home/.snapshots world:/srv/.snapshots; do
	name=${entry%%:*}
	dir=${entry#*:}
	snapshot=$(ls -d "$dir/$name".* | sort | tail -n 1)
	file="$out/$name-$date.btrfs.zst.age"

	btrfs send -q -f "$work/$name.stream" "$snapshot"
	zstd -q -f -o "$work/$name.zst" "$work/$name.stream"
	age -R "$recipient" -o "$file.new" "$work/$name.zst"
	rm -f "$work/$name.stream" "$work/$name.zst"
	# encrypted ∴ may be readable, main pc fetches as server user
	chmod 644 "$file.new"
	mv "$file.new" "$file"

	ls -t "$out/$name"-*.age | tail -n +$((keep + 1)) | while read -r old; do
		rm -f "$old"
	done
done

# not on those subvolumes: keys, w/o them new machine gets new yggdrasil, i2p, lokinet, onion + ssh addresses
# restore: age -d ... | zstd -d | tar -x -C /
set --
for path in etc/yggdrasil-private.conf etc/ssh var/lib/i2pd var/lib/gmid var/lib/smolnet-tls \
	var/lib/lokinet var/lib/tildefriends var/lib/nostr var/lib/arti/state var/lib/nncp \
	var/lib/ipfs/config; do
	[ ! -e "/$path" ] || set -- "$@" "$path"
done
file="$out/system-$date.tar.zst.age"
# 1 = file changed while reading, 2 = real error
tar -C / -cf "$work/system.tar" "$@" || [ "$?" -eq 1 ]
zstd -q -f -o "$work/system.zst" "$work/system.tar"
age -R "$recipient" -o "$file.new" "$work/system.zst"
rm -f "$work/system.tar" "$work/system.zst"
chmod 644 "$file.new"
mv "$file.new" "$file"
ls -t "$out/system"-*.age | tail -n +$((keep + 1)) | while read -r old; do
	rm -f "$old"
done

touch "$out/last-success"
