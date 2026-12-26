#!/bin/sh
# root, every minute: applies repo when server-apply left request. own clone ∴ my user cant change what root applies
set -eu
PATH=$PATH:/run/current-system/profile/bin:/run/current-system/profile/sbin
export HOME=/root SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt SSL_CERT_DIR=/etc/ssl/certs

requests=/run/server-apply
mkdir -p "$requests"
chown root:users "$requests"
chmod 770 "$requests"
[ -e "$requests/request" ] || exit 0
# 1 run at a time, request waits. kernel drops lock when run dies
exec 9> /run/server-apply.flock
flock -n 9 || exit 0
rm -f "$requests/request"

exec >> /var/log/server-apply.log 2>&1
status=/var/log/server-apply.status
echo "== $(date '+%F %T')"
# died w/o fail (set -e, reboot, killed) ≠ still ok from last time
finished=
trap '[ -n "$finished" ] || fail "stopped halfway, see /var/log/server-apply.log"' EXIT
trap 'exit 1' HUP INT TERM
fail() {
	finished=1
	echo "server-apply: failed, $1"
	echo "failed $(date '+%F %R'), $1" > "$status"
	exit 1
}

repo=/var/lib/server-apply/repo
mkdir -p /var/lib/server-apply
[ -d "$repo" ] || git clone https://github.com/deanlemans/dotfiles.git "$repo" || fail "git clone"
git -C "$repo" fetch origin || fail "git fetch"
head=$(git -C "$repo" rev-parse origin/main) || fail "git"
# only commits signed w/ my key ∴ stolen github login doesnt get root
# key of running system ≠ fetched repo. empty common.conf = no keyboxd (gnupg 2.4)
keyring=/var/lib/server-apply/gnupg
rm -rf "$keyring"
mkdir -m 700 "$keyring"
: > "$keyring/common.conf"
printf 'quiet\ntrusted-key %s\n' 59C640C7FF5690CBA59957F74C7BD32EA0C2C15F > "$keyring/gpg.conf"
# not --import ∵ that wants gpg-agent
GNUPGHOME=$keyring gpg --dearmor < /etc/server-apply-key.asc > "$keyring/pubring.gpg" ||
	fail "cant read /etc/server-apply-key.asc"
GNUPGHOME=$keyring git -C "$repo" verify-commit "$head" || fail "$head isnt signed w/ my key, not applied"
# old commits are signed too ∴ stolen login could bring back fixed holes. HEAD = applied last
# date ≠ ancestor ∵ i rewrite pushed commits. older on purpose = git revert, not reset
[ "$(git -C "$repo" show -s --format=%ct "$head")" -ge "$(git -C "$repo" show -s --format=%ct HEAD)" ] ||
	fail "$head is older than what was applied last, not applied"
git -C "$repo" reset --hard "$head" || fail "git"
commit=$(git -C "$repo" rev-parse --short HEAD)
echo "commit $commit"

guix time-machine -C "$repo/guix/channels.scm" -- system reconfigure "$repo/guix/server/config.scm" || {
	# guix only says where log of failed build is
	build_log=$(tac /var/log/server-apply.log | sed "/^== /q" | sed -n "s/^View build log at '\(.*\)'\.$/\1/p" | tail -n 1)
	[ -z "$build_log" ] || gzip -dc "$build_log" | tail -n 20
	fail "reconfigure, the old system keeps running"
}

failed=
while read -r service; do
	if ! herd status "$service" > /dev/null 2>&1; then
		# renamed while running: shepherd keeps old one, site.scm has (daemon '(new old) ...)
		old=$(sed -n "s/.*(daemon '($service \([a-z-]*\)).*/\1/p" "$repo/guix/server/site/site.scm")
		echo "$service not loaded: herd stop ${old:-<its old name>}, then server-apply again (or reboot)"
		failed="$failed $service"
		continue
	fi
	herd enable "$service" && herd restart "$service" || {
		echo "$service failed"
		failed="$failed $service"
	}
done < /etc/restart-services

# status page shows it now, not in 10 min
herd trigger status-snapshot || failed="$failed status-snapshot"

[ -z "$failed" ] || fail "$commit, restart failed:$failed"
echo "server-apply: ok"
echo "ok $(date '+%F %R'), $commit" > "$status"
finished=1
