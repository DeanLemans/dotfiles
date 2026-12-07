#!/bin/sh
# root, every minute (config.scm): applies the repo when server-apply (run as my user, no sudo) left
# /run/server-apply/request. own clone over https ∴ my user cant change what root applies.
# reconfigure, build arti + nostr (as the user build: crates run code while building, root only
# copies the binaries), restart what a reconfigure leaves on the old config, put the minecraft files in place.
# log /var/log/server-apply.log, result /var/log/server-apply.status (server-status shows it)
set -eu
PATH=$PATH:/run/current-system/profile/bin:/run/current-system/profile/sbin
export HOME=/root SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt SSL_CERT_DIR=/etc/ssl/certs

requests=/run/server-apply
mkdir -p "$requests"
chown root:users "$requests"
chmod 770 "$requests"
[ -e "$requests/request" ] || exit 0
# a run is going: the request stays for the next minute
mkdir /run/server-apply.lock 2> /dev/null || exit 0
trap 'rmdir /run/server-apply.lock' EXIT
rm -f "$requests/request"

exec >> /var/log/server-apply.log 2>&1
status=/var/log/server-apply.status
echo "== $(date '+%F %T')"
fail() {
	echo "server-apply: failed, $1"
	echo "failed $(date '+%F %R'), $1" > "$status"
	exit 1
}

# readable by build (channels.scm), the repo is public anyway
repo=/var/lib/server-apply/repo
mkdir -p /var/lib/server-apply
[ -d "$repo" ] || git clone https://github.com/deanlemans/dotfiles.git "$repo" || fail "git clone"
git -C "$repo" fetch origin || fail "git fetch"
head=$(git -C "$repo" rev-parse origin/main) || fail "git"
# only commits signed w/ my key (gpgsign on main): a stolen github login doesnt get root. the key is
# the one of the running system (config.scm), not the fetched repos ∴ a new key counts after one apply.
# fresh keyring every run, an old key never stays. empty common.conf: no keyboxd daemon (gnupg 2.4)
keyring=/var/lib/server-apply/gnupg
rm -rf "$keyring"
mkdir -m 700 "$keyring"
: > "$keyring/common.conf"
GNUPGHOME=$keyring gpg --batch --quiet --no-autostart --import /etc/server-apply-key.asc ||
	fail "cant import /etc/server-apply-key.asc"
GNUPGHOME=$keyring git -C "$repo" verify-commit "$head" || fail "$head isnt signed w/ my key, not applied"
git -C "$repo" reset --hard "$head" || fail "git"
commit=$(git -C "$repo" rev-parse --short HEAD)
echo "commit $commit"

guix time-machine -C "$repo/guix/channels.scm" -- system reconfigure "$repo/guix/server/config.scm" ||
	fail "reconfigure, the old system keeps running"

# after the reconfigure, it makes the user build
build=/var/lib/build
install -d -o build -g build -m 700 "$build"
# guix util-linux has no runuser/setpriv (no pam, libcap-ng), s6-setuidgid only switches the user
# fixed target dir: a failed build keeps what did compile, the next try starts from there (not /tmp)
as_build() {
	s6-setuidgid build env HOME="$build" CARGO_TARGET_DIR="$build/target" "$@"
}
cargo_install() { # packages... -- cargo install ... (--root goes on the end)
	as_build guix time-machine -C "$repo/guix/channels.scm" -- shell "$@" --root "$build"
}

# root owned copy, read as build ∴ a symlink planted by build only reaches what build can read.
# built outside the system ∴ guix gc doesnt know it, the libraries it loads get gc roots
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

failed=0
# arti isnt in guix + needs the onion-service-service feature (not in the default build).
# a new version takes a while (rust, ~400 crates), 1.92+ rust needed for 2.9
arti_version=2.9.0
if cargo_install rust rust:cargo gcc-toolchain pkg-config openssl -- \
	cargo install arti --version "$arti_version" --locked \
	--features onion-service-service,static-sqlite; then
	put_binary arti arti || failed=1
else
	echo "arti didnt compile, the old one stays"
	failed=1
fi
# nostr relay: not in guix either. make: jemalloc builds w/ it
nostr_commit=dbf922f5c13b44e96b8509e111a96db37784b9e1
if cargo_install rust rust:cargo gcc-toolchain cmake make protobuf pkg-config openssl -- \
	cargo install --git https://github.com/scsibug/nostr-rs-relay --rev "$nostr_commit" --locked \
	nostr-rs-relay; then
	put_binary nostr nostr-rs-relay || failed=1
else
	echo "nostr relay didnt compile, the old one stays"
	failed=1
fi

# written by config.scm
for service in $(cat /etc/restart-services) $changed; do
	if ! herd status "$service" > /dev/null 2>&1; then
		# renamed while the old one runs: shepherd keeps the old one. site.scm has (daemon '(new old) ...)
		old=$(sed -n "s/.*(daemon '($service \([a-z-]*\)).*/\1/p" "$repo/guix/server/site.scm")
		echo "$service not loaded: herd stop ${old:-<its old name>}, then server-apply again (or reboot)"
		failed=1
		continue
	fi
	herd enable "$service" && herd restart "$service" || {
		echo "$service failed"
		failed=1
	}
done
# after sops-secrets: it needs the secrets
s6-setuidgid minecraft /bin/sh /etc/minecraft/deploy || {
	echo "minecraft files failed"
	failed=1
}

# the status page + finger show it right away, not after the next 10 min (status-snapshot.sh)
herd trigger status-snapshot || failed=1

[ "$failed" -eq 0 ] || fail "$commit, see the log"
echo "server-apply: ok"
echo "ok $(date '+%F %R'), $commit" > "$status"
