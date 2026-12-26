#!/bin/sh
# what guix doesnt have = nobody updates it but me: prints which ones have a newer version. changes nothing, version + hash go in by hand
# not in here: guppy, wak + pele, no tags for their versions
set -eu
cd "$(dirname "$0")/server"

pinned_version() { # name
	cat ./*.scm ./*/*.scm | sed -n "s/.*([a-z][a-z-]* \"$1\" \"\([^\"]*\)\".*/\1/p
		/(name \"$1\")/,/(version/s/.*(version \"\([^\"]*\)\").*/\1/p"
}
# tag w/ letters behind version = beta ETC
newest_version() { # repo, what tags have before version
	GIT_TERMINAL_PROMPT=0 timeout 60 git ls-remote --tags --refs --sort=version:refname "$1" |
		sed -n "s|.*refs/tags/$2\([0-9.]*\)\$|\1|p" | tail -n 1
}

failed=0
while read -r name repo tag_prefix; do
	pinned=$(pinned_version "$name")
	newest=$(newest_version "$repo" "$tag_prefix")
	if [ -z "$pinned" ] || [ -z "$newest" ]; then
		echo "newer-versions: $name: no version in guix/server or no tags on $repo" >&2
		failed=1
	elif [ "$pinned" != "$newest" ]; then
		echo "$name $pinned > $newest, $repo"
	fi
done << PROGRAMS
arti https://gitlab.torproject.org/tpo/core/arti.git arti-v
duf https://github.com/muesli/duf v
force-graph https://github.com/vasturiano/force-graph v
lazygit https://github.com/jesseduffield/lazygit v
lokinet https://github.com/oxen-io/lokinet v
lychee https://github.com/lycheeverse/lychee lychee-v
navidrome https://github.com/navidrome/navidrome v
python-lxmf https://github.com/markqvist/lxmf
python-nomadnet https://github.com/markqvist/nomadnet
python-rns https://github.com/markqvist/Reticulum
tildefriends https://dev.tildefriends.net/cory/tildefriends.git v
wtf https://github.com/wtfutil/wtf v
PROGRAMS
exit "$failed"
