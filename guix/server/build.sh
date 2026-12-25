#!/bin/sh
# root, after each apply + daily: arti + nostr (not in guix). built as user build ∵ crates run code while building
# $1 = channels.scm of applied system
set -eu
PATH=$PATH:/run/current-system/profile/bin:/run/current-system/profile/sbin
export HOME=/root SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt SSL_CERT_DIR=/etc/ssl/certs
channels=$1

# kernel drops lock when run dies
exec 9> /run/server-build.flock
flock -n 9 || exit 0
exec >> /var/log/server-build.log 2>&1
echo "== $(date '+%F %T')"

build=/var/lib/build
install -d -o build -g build -m 700 "$build"
# s6-setuidgid ∵ guix util-linux has no runuser/setpriv. fixed target dir ∴ retry reuses what compiled
as_build() {
	# 9>&- ∵ smth a crate leaves running would keep lock
	s6-setuidgid build env HOME="$build" CARGO_TARGET_DIR="$build/target" "$@" 9>&-
}
cargo_install() { # packages... -- cargo install ...
	as_build guix time-machine -C "$channels" -- shell "$@" --root "$build"
}

# read as build ∴ planted symlink cant reach root files. gc roots ∵ guix doesnt know these binaries
changed=
put_binary() { # name file
	dir=/var/lib/$1-bin
	mkdir -p "$dir"
	as_build cat "$build/bin/$2" > "$dir/$2.new" || return 1
	chmod 755 "$dir/$2.new"
	if cmp -s "$dir/$2.new" "$dir/$2"; then
		rm "$dir/$2.new"
		return 0
	fi
	mv "$dir/$2.new" "$dir/$2"
	rm -rf "/var/guix/gcroots/$1"
	mkdir "/var/guix/gcroots/$1"
	grep -a -o '/gnu/store/[a-z0-9]\{32\}-[A-Za-z0-9._+-]*' "$dir/$2" | sort -u |
		while IFS= read -r path; do
			ln -s "$path" "/var/guix/gcroots/$1/${path##*/}"
		done
	changed="$changed $1"
}

failed=
# onion-service-service isnt in default build. 2.9 needs rust 1.92+
arti_version=2.9.0
if cargo_install rust rust:cargo gcc-toolchain pkg-config openssl -- \
	cargo install arti --version "$arti_version" --locked \
	--features onion-service-service,static-sqlite; then
	put_binary arti arti || failed="$failed arti"
else
	echo "arti didnt compile, the old one stays"
	failed="$failed arti"
fi
# for jemalloc
nostr_commit=dbf922f5c13b44e96b8509e111a96db37784b9e1
if cargo_install rust rust:cargo gcc-toolchain cmake make protobuf pkg-config openssl -- \
	cargo install --git https://github.com/scsibug/nostr-rs-relay --rev "$nostr_commit" --locked \
	nostr-rs-relay; then
	put_binary nostr nostr-rs-relay || failed="$failed nostr"
else
	echo "nostr relay didnt compile, the old one stays"
	failed="$failed nostr"
fi

for service in $changed; do
	# off (ram), restart would start it
	[ "$service" != nostr ] || herd status nostr | grep -q 'It is running' || continue
	herd restart "$service" || failed="$failed restart-$service"
done

if [ -n "$failed" ]; then
	echo "server-build: failed:$failed"
	echo "failed $(date '+%F %R'):$failed, the old binaries stay" > /var/log/server-build.status
	exit 1
fi
echo "server-build: ok"
echo "ok $(date '+%F %R')${changed:+, new:$changed}" > /var/log/server-build.status
