#!/bin/sh
# runs as root from a shepherd timer. btrbk makes the snapshots (retention in
# btrbk.conf), then the newest snapshot of each subvolume goes as a full btrfs
# send stream > zstd > age (post-quantum, backup-recipient.txt) into /var/backups.
# encrypted before it leaves the server, the private key is only on my main pc
# fetch: scp -r <user>@<server>:/var/backups/ . ; restore:
#   age -d -i ~/.config/age/backup.key f.age | zstd -d | btrfs receive <dir>
set -eu
PATH=/run/current-system/profile/bin:/run/current-system/profile/sbin
btrbk_conf=$1
recipient=$2
out=/var/backups
work=/var/lib/backup-work
keep=3   # encrypted files per subvolume

umask 077
mkdir -p /home/.snapshots /srv/minecraft/.snapshots "$out" "$work"
chmod 755 "$out"

btrbk -c "$btrbk_conf" run

date=$(date +%F)
for entry in home:/home/.snapshots world:/srv/minecraft/.snapshots; do
	name=${entry%%:*}
	dir=${entry#*:}
	snapshot=$(ls -d "$dir/$name".* | sort | tail -n 1)
	file="$out/$name-$date.btrfs.zst.age"

	btrfs send -q -f "$work/$name.stream" "$snapshot"
	zstd -q -f -o "$work/$name.zst" "$work/$name.stream"
	age -R "$recipient" -o "$file.new" "$work/$name.zst"
	rm -f "$work/$name.stream" "$work/$name.zst"
	# only encrypted data is readable by others, so the main pc can fetch it as the server user
	chmod 644 "$file.new"
	mv "$file.new" "$file"

	ls -t "$out/$name"-*.age | tail -n +$((keep + 1)) | while read -r old; do
		rm -f "$old"
	done
done

# keys + data of the system, not on those subvolumes. without them a new machine gets new
# yggdrasil, i2p, lokinet + ssh addresses. restore: age -d ... | zstd -d | tar -x -C /
set --
for path in etc/yggdrasil-private.conf etc/ssh var/lib/i2pd var/lib/gmid var/lib/smolnet-tls \
	var/lib/lokinet var/lib/tildefriends var/lib/nostr; do
	[ ! -e "/$path" ] || set -- "$@" "$path"
done
file="$out/system-$date.tar.zst.age"
# 1 = a file changed while reading (running daemons), 2 = real error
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
