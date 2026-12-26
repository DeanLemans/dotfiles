#!/bin/sh
# before java: downloads + configs of applied system for 1 server
# ⚠ removes jars + datapack zips repo doesnt list
set -eu
. /etc/minecraft/env
cd "$MC_DATA_DIR"

server=${1:-}
case $server in
	purpur)
		mine() { case $1 in purpur-server/* | world/* | datapacks-available/*) return 0 ;; *) return 1 ;; esac }
		set -- purpur-server/plugins/*.jar world/datapacks/*.zip datapacks-available/*.zip
		;;
	velocity)
		mine() { case $1 in velocity/*) return 0 ;; *) return 1 ;; esac }
		set -- velocity/plugins/*.jar velocity/plugins/*/extensions/*.jar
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
# server-status problems shows it till next deploy
problems=$MC_DATA_DIR/.deploy-problems-$server
rm -f "$problems"

put() { # source destination mode
	cmp -s "$1" "$2" && return 0
	mkdir -p "${2%/*}" && rm -f "$2.new" && cp "$1" "$2.new" && chmod "$3" "$2.new" && mv "$2.new" "$2" &&
		echo "updated $2"
}

# destinations relative to $MC_DATA_DIR
while read -r source destination; do
	mine "$destination" || continue
	put "$source" "$destination" 644
	printf '%s\n' "$destination" >> "$work/deployed"
done < /etc/minecraft/downloads

# as yq paths, deleted ∴ server writes its default
removed_keys() { # format last current
	yq -p "$1" -o json "$2" > "$work/last.json" &&
		yq -p "$1" -o json "$3" > "$work/current.json" &&
		jq -rn --slurpfile last "$work/last.json" --slurpfile current "$work/current.json" '
		def leaves: to_entries[] | .key as $k
			| if (.value | type) == "object" then .value | leaves | [$k] + . else [$k] end;
		[$current[0] // {} | leaves] as $keep
		| [$last[0] // {} | leaves | select(. as $path | $keep | index([$path]) | not)]
		| map("." + (map("[" + tojson + "]") | join(""))) | join(", ")'
}

# overrides get merged into servers own file ∴ it keeps defaults + migrations. > $work/merged
# set -e doesnt work in here (called w/ if) ∴ || return
merge() { # repo_file filled_file destination mode
	case $3 in
		*.properties) format=props ;;
		*.json) format=json ;;
		*) format=yaml ;;
	esac
	last=.mc-overrides/$3
	if [ ! -f "$3" ]; then
		cp -f "$2" "$work/merged"
	else
		cp -f "$3" "$work/merged"
		if [ -f "$last" ]; then
			removed=$(removed_keys "$format" "$last" "$1") || return 1
			[ -z "$removed" ] || yq -i -p "$format" -o "$format" "del($removed)" "$work/merged" || return 1
		fi
		yq eval-all -p "$format" -o "$format" 'select(fileIndex == 0) * select(fileIndex == 1)' \
			"$work/merged" "$2" > "$work/merged.new" || return 1
		mv "$work/merged.new" "$work/merged"
	fi
	put "$work/merged" "$3" "$4" && mkdir -p "${last%/*}" && cp -f "$1" "$last"
}

(cd /etc/minecraft/configs && find . -type f) > "$work/configs"
while IFS= read -r file; do
	file=${file#./}
	source=/etc/minecraft/configs/$file
	mine "$file" || continue
	mode=644
	[ ! -x "$source" ] || mode=755
	filled=$source
	if grep -q '@MC_[A-Z_]*_SECRET@' "$source"; then
		mode=600
		# over stdin ∴ not in process list
		printf 's|@MC_FORWARDING_SECRET@|%s|g\ns|@MC_MANAGEMENT_SECRET@|%s|g\n' "$forwarding" "$management" |
			sed -f - "$source" > "$work/filled"
		filled=$work/filled
	fi
	case $file in
		world/datapacks/*) ;;
		*.yml | *.json | *.properties)
			if ! merge "$source" "$filled" "$file" "$mode"; then
				# w/ secret = who may log in ∴ never start w/ smth else
				[ "$mode" != 600 ] || {
					echo "mc-deploy: cant merge $file, it has a secret in it ∴ $server doesnt start" >&2
					exit 1
				}
				echo "$server: cant merge $file, runs w/ its old one. why: ~minecraft/.local/state/$server.log" | tee -a "$problems"
			fi
			continue
			;;
	esac
	put "$filled" "$file" "$mode"
done < "$work/configs"

for file in "$@"; do
	[ -e "$file" ] || continue
	grep -qxF -- "$file" "$work/deployed" && continue
	rm -f -- "$file"
	echo "removed $file, not in minecraft-files.txt"
done

# own datapacks = repo ∴ files + packs it dropped go
if [ "$server" = purpur ] && [ -d world/datapacks ]; then
	find world/datapacks -mindepth 2 -type f | while IFS= read -r file; do
		grep -qxF -- "./$file" "$work/configs" && continue
		rm -f -- "$file"
		echo "removed $file, not in the repo"
	done
	find world/datapacks -mindepth 1 -type d -empty -delete
fi
