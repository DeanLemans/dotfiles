#!/bin/sh
# mc-run.sh, before java: downloads + configs of the applied system for one server, repo wins.
# jars + datapack zips in the folders below that the repo doesnt list get removed
set -eu
. /etc/minecraft/env
cd "$HOME"

case ${1:-} in
	purpur)
		mine() { case $1 in "$HOME"/purpur-server/* | "$MC_WORLD_DIR"/*) return 0 ;; *) return 1 ;; esac }
		set -- "$HOME"/purpur-server/plugins/*.jar "$MC_WORLD_DIR"/world/datapacks/*.zip \
			"$MC_WORLD_DIR"/datapacks-available/*.zip
		;;
	velocity)
		mine() { case $1 in "$HOME"/velocity/*) return 0 ;; *) return 1 ;; esac }
		set -- "$HOME"/velocity/plugins/*.jar "$HOME"/velocity/plugins/*/extensions/*.jar
		;;
	*)
		echo "usage: mc-deploy.sh purpur|velocity" >&2
		exit 1
		;;
esac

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

put() { # source destination mode
	cmp -s "$1" "$2" && return 0
	mkdir -p "${2%/*}"
	rm -f "$2.new"
	cp "$1" "$2.new"
	chmod "$3" "$2.new"
	mv "$2.new" "$2"
	echo "updated $2"
}

while read -r source destination; do
	case $destination in /*) ;; *) destination=$HOME/$destination ;; esac
	mine "$destination" || continue
	put "$source" "$destination" 644
	printf '%s\n' "$destination" >> "$work/deployed"
done < /etc/minecraft/downloads

(cd /etc/minecraft/configs && find . -type f) > "$work/configs"
while IFS= read -r file; do
	file=${file#./}
	source=/etc/minecraft/configs/$file
	case $file in
		datapacks/*) destination=$MC_WORLD_DIR/world/$file ;;
		*) destination=$HOME/$file ;;
	esac
	mine "$destination" || continue
	mode=644
	[ ! -x "$source" ] || mode=755
	if grep -q '@MC_[A-Z_]*_SECRET@' "$source"; then
		mode=600
		# over stdin ∴ not in the process list
		printf 's|@MC_FORWARDING_SECRET@|%s|g\ns|@MC_MANAGEMENT_SECRET@|%s|g\n' "$forwarding" "$management" |
			sed -f - "$source" > "$work/filled"
		source=$work/filled
	fi
	put "$source" "$destination" "$mode"
done < "$work/configs"

for file in "$@"; do
	[ -e "$file" ] || continue
	grep -qxF -- "$file" "$work/deployed" && continue
	rm -f -- "$file"
	echo "removed $file, not in minecraft-files.txt"
done
