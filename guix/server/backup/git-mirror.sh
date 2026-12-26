#!/bin/sh
# root, daily: copy of my public repos ∴ code + history survive github losing/locking my account
# git-mirror.sh <folder of user git> <https url...>, git daemon (networks.scm) serves them read only
set -u
folder=$1
shift

# no --prune + reflogs ∴ branches somebody deletes on github stay, overwritten commits stay 30 days (gc.reflogExpireUnreachable)
as_git() { s6-setuidgid git env HOME="$folder" git "$@"; }
failed=
for url in "$@"; do
	repo=$folder/$(basename "$url" .git)
	if [ -d "$repo" ]; then
		as_git -C "$repo" fetch -q origin '+refs/heads/*:refs/heads/*'
	else
		as_git clone -q --bare -c core.logAllRefUpdates=always "$url" "$repo"
	fi || failed="$failed $url"
done
[ -z "$failed" ] || {
	echo "git-mirror: failed:$failed" >&2
	exit 1
}
