#!/bin/sh
# runs as the user minecraft, apply.sh calls it after a reconfigure: puts the downloads, configs +
# own datapacks of the system into place. repo wins, what a server changed gets overwritten.
# removes what an earlier run put there + the repo no longer has, other files stay
set -eu
. /etc/minecraft/env
cd "$HOME"

for secret in mc-forwarding-secret mc-management-secret; do
	if [ ! -s "/run/secrets/$secret" ]; then
		echo "mc-deploy: no /run/secrets/$secret (as root: herd restart sops-secrets)" >&2
		exit 1
	fi
done
forwarding=$(cat /run/secrets/mc-forwarding-secret)
management=$(cat /run/secrets/mc-management-secret)

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
: > "$work/deployed"
changed=0

# a new file + rename: a running java keeps reading the old one
put() { # source destination mode
	cmp -s "$1" "$2" && return 0
	mkdir -p "${2%/*}"
	rm -f "$2.new"
	cp "$1" "$2.new"
	chmod "$3" "$2.new"
	mv "$2.new" "$2"
	echo "updated $2"
	changed=1
}

# jars + datapacks, lines "store_file destination"
while read -r source destination; do
	case $destination in /*) ;; *) destination=$HOME/$destination ;; esac
	put "$source" "$destination" 644
	printf '%s\n' "$destination" >> "$work/deployed"
done < /etc/minecraft/downloads

(cd /etc/minecraft/configs && find . -type f) > "$work/configs"
while IFS= read -r file; do
	file=${file#./}
	source=/etc/minecraft/configs/$file
	case $file in
		datapacks/*)
			destination=$MC_WORLD_DIR/world/$file
			printf '%s\n' "$destination" >> "$work/deployed"
			;;
		*) destination=$HOME/$file ;;
	esac
	mode=644
	[ ! -x "$source" ] || mode=755
	if grep -q '@MC_[A-Z_]*_SECRET@' "$source"; then
		mode=600
		# the secrets go in over stdin ∴ never in a process list
		printf 's|@MC_FORWARDING_SECRET@|%s|g\ns|@MC_MANAGEMENT_SECRET@|%s|g\n' "$forwarding" "$management" |
			sed -f - "$source" > "$work/filled"
		source=$work/filled
	fi
	put "$source" "$destination" "$mode"
done < "$work/configs"

if [ -f .deployed ]; then
	while IFS= read -r old; do
		grep -qxF -- "$old" "$work/deployed" && continue
		rm -f -- "$old"
		echo "removed $old"
		changed=1
	done < .deployed
fi
cp "$work/deployed" .deployed

# a new machine wouldnt get these
for file in "$HOME"/purpur-server/plugins/*.jar "$HOME"/velocity/plugins/*.jar \
	"$HOME"/velocity/plugins/*/extensions/*.jar "$MC_WORLD_DIR"/world/datapacks/*.zip; do
	[ -e "$file" ] || continue
	grep -qxF -- "$file" "$work/deployed" || echo "not in minecraft-files.txt: $file"
done

[ "$changed" -eq 0 ] || echo "mc restart to load the changes"
