#!/bin/sh
# newer versions for minecraft-files.txt. stays on minecraft version of purpur line
# check = prints path<tab>version<tab>state<tab>link. update = rewrites url + hash (main pc)
set -euf # -f: loader lists like ["datapack"] arent globs
mode=${1:-}
manifest=${2:-${0%/*}/minecraft-files.txt}
case $mode in check | update) ;; *)
	echo "usage: mc-files.sh check|update [minecraft-files.txt]" >&2
	exit 1
	;;
esac
[ -f "$manifest" ] || {
	echo "mc-files: no $manifest" >&2
	exit 1
}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

get() {
	curl -fsS -m 20 -A mc-files "$@"
}

minecraft=$(sed -n 's|.*api\.purpurmc\.org/v2/purpur/\([^/]*\)/.*|\1|p' "$manifest" | head -n 1)
[ -n "$minecraft" ] || {
	echo "mc-files: no purpur line in $manifest, it says the minecraft version" >&2
	exit 1
}

grep -v '^#' "$manifest" | grep -v '^ *$' > "$work/lines" || :

loaders() { # path
	case $1 in
		# 2nd file of the datapack version
		resourcepack/jakes-build-tools.zip) echo '["datapack"]' ;;
		resourcepack/*) echo '["minecraft"]' ;;
		*.zip) echo '["datapack"]' ;;
		velocity/*) echo '["velocity"]' ;;
		*) echo '["paper","purpur","spigot","bukkit"]' ;;
	esac
}

# 1 request /loader group. modrinth.tsv: hash version new_url new_hash new_version slug ("-" = none)
: > "$work/modrinth.tsv"
: > "$work/modrinth.failed"
while read -r hash path url; do
	case $url in https://cdn.modrinth.com/*) printf '%s %s\n' "$(loaders "$path")" "$hash" ;; esac
done < "$work/lines" | sort -u > "$work/modrinth.hashes"
cut -d' ' -f1 "$work/modrinth.hashes" | sort -u | while read -r group; do
	grep -F "$group " "$work/modrinth.hashes" | cut -d' ' -f2 | jq -R . |
		jq -s --argjson loaders "$group" --arg minecraft "$minecraft" \
			'{hashes: ., algorithm: "sha512", loaders: $loaders, game_versions: [$minecraft], version_types: ["release"]}' \
			> "$work/request"
	if get -H 'Content-Type: application/json' -d @"$work/request" \
		https://api.modrinth.com/v2/version_files/update > "$work/newest" &&
		jq '{hashes, algorithm}' "$work/request" |
		get -H 'Content-Type: application/json' -d @- https://api.modrinth.com/v2/version_files > "$work/current" &&
		get -G --data-urlencode "ids=$(jq -c '[.[].project_id] | unique' "$work/current")" \
			https://api.modrinth.com/v2/projects > "$work/projects"; then
		# published later ∴ beta isnt "updated" to older release
		jq -r --slurpfile newest "$work/newest" --slurpfile projects "$work/projects" '
			to_entries[] | .key as $hash | .value as $current | $newest[0][$hash] as $new
			| any($current.files[]?; .hashes.sha512 == $hash and .file_type == "required-resource-pack") as $resourcepack
			| (($new.files // []) | if $resourcepack then map(select(.file_type == "required-resource-pack"))[0]
			   else (map(select(.primary)) + .)[0] end) as $file
			| [$hash, $current.version_number]
			  + (if $new != null and $file != null and $file.hashes.sha512 != $hash
			        and $new.date_published > $current.date_published
			     then [$file.url, $file.hashes.sha512, $new.version_number] else ["-", "-", "-"] end)
			  + [([$projects[0][] | select(.id == $current.project_id) | .slug][0] // "-")]
			| @tsv' "$work/current" >> "$work/modrinth.tsv"
	else
		printf '%s\n' "$group" >> "$work/modrinth.failed"
	fi
done

# sets version, state, link, new_url, new_version
other() { # path url
	new_url=
	case $2 in
		https://api.purpurmc.org/*)
			build=$(printf '%s' "$2" | sed 's|.*/purpur/[^/]*/\([0-9]*\)/download|\1|')
			version="build $build"
			link=https://purpurmc.org/download/purpur
			latest=$(get "https://api.purpurmc.org/v2/purpur/$minecraft" | jq -er .builds.latest) || return 1
			[ "$latest" = "$build" ] || new_url=https://api.purpurmc.org/v2/purpur/$minecraft/$latest/download
			new_version="build $latest"
			;;
		https://fill-data.papermc.io/*/velocity-*)
			version=$(printf '%s' "${2##*/velocity-}" | sed 's/\.jar$//')
			link=https://papermc.io/downloads/velocity
			newest=$(get https://fill.papermc.io/v3/projects/velocity/versions |
				jq -er '[.versions[].version.id | select(test("SNAPSHOT") | not)][0]') || return 1
			latest=$(get "https://fill.papermc.io/v3/projects/velocity/versions/$newest/builds/latest") || return 1
			candidate=$(printf '%s' "$latest" | jq -er '.downloads["server:default"].url') || return 1
			id=$(printf '%s' "$latest" | jq -er .id) || return 1
			[ "$candidate" = "$2" ] || new_url=$candidate
			new_version="$newest-$id"
			;;
		https://download.geysermc.org/v2/projects/*)
			project=$(printf '%s' "$2" | sed 's|.*/projects/\([^/]*\)/.*|\1|')
			platform=${2##*/}
			version=$(printf '%s' "$2" | sed 's|.*/versions/\([^/]*\)/builds/\([^/]*\)/.*|\1 build \2|')
			link=https://geysermc.org/download
			newest=$(get "https://download.geysermc.org/v2/projects/$project" | jq -er '.versions[-1]') || return 1
			build=$(get "https://download.geysermc.org/v2/projects/$project/versions/$newest/builds" |
				jq -er '.builds[-1].build') || return 1
			candidate=https://download.geysermc.org/v2/projects/$project/versions/$newest/builds/$build/downloads/$platform
			[ "$candidate" = "$2" ] || new_url=$candidate
			new_version="$newest build $build"
			;;
		https://github.com/*/releases/download/*)
			# same kind of tag (weekly-, v..) + asset w/ same start + end: vane-core- + .jar, Minepacks- + -Standalone.jar
			repo=$(printf '%s' "$2" | sed 's|https://github.com/\([^/]*/[^/]*\)/.*|\1|')
			tag=$(printf '%s' "$2" | sed 's|.*/releases/download/\([^/]*\)/.*|\1|')
			asset=${2##*/}
			start=$(printf '%s' "$asset" | sed 's/-[0-9].*/-/')
			end=-${asset##*-}
			case $end in -[0-9]*) end=.${asset##*.} ;; esac
			version=$tag
			link=https://github.com/$repo/releases
			# once /repo ∵ github allows 60 requests an hour w/o login
			releases=$work/github-$(printf '%s' "$repo" | tr / -).json
			[ ! -f "$releases.failed" ] || return 1
			[ -s "$releases" ] || get "https://api.github.com/repos/$repo/releases?per_page=20" > "$releases" || {
				: > "$releases.failed"
				return 1
			}
			candidate=$(jq -r --arg kind "$(printf '%s' "$tag" | tr -d 0-9)" \
				--arg start "$start" --arg end "$end" '
				[.[] | select((.draft | not) and (.tag_name | gsub("[0-9]"; "")) == $kind)
				 | .assets[] | select((.name | startswith($start)) and (.name | endswith($end)))
				 | .browser_download_url][0] // empty' "$releases") || return 1
			[ -n "$candidate" ] || return 1
			[ "$candidate" = "$2" ] || new_url=$candidate
			new_version=$(printf '%s' "$candidate" | sed 's|.*/releases/download/\([^/]*\)/.*|\1|')
			;;
		*)
			version='?'
			state="check by hand"
			link=$2
			return 0
			;;
	esac
	if [ -n "$new_url" ]; then state="NEWER: $new_version"; else state=ok; fi
}

cp "$manifest" "$work/new"
while read -r hash path url; do
	version= new_version= state= link= new_url= new_hash=
	case $url in
		https://cdn.modrinth.com/*)
			found=$(grep "^$hash	" "$work/modrinth.tsv" | head -n 1) || found=
			if [ -n "$found" ]; then
				version=$(printf '%s' "$found" | cut -f2)
				new_url=$(printf '%s' "$found" | cut -f3)
				new_hash=$(printf '%s' "$found" | cut -f4)
				new_version=$(printf '%s' "$found" | cut -f5)
				link=https://modrinth.com/project/$(printf '%s' "$found" | cut -f6)
				if [ "$new_url" = - ]; then
					new_url= new_hash= state=ok
				else
					state="NEWER: $new_version"
				fi
			elif grep -qxF -- "$(loaders "$path")" "$work/modrinth.failed"; then
				version='?' state="NOT CHECKED" link=$url
			else
				# modrinth knows every hash it has ∴ taken down. cdn can stop too, keep a copy
				version='?' state=GONE link=$url
			fi
			;;
		*)
			if ! other "$path" "$url"; then
				version=${version:-'?'} state="NOT CHECKED" link=${link:-$url} new_url=
			fi
			;;
	esac
	if [ "$mode" = check ]; then
		printf '%s\t%s\t%s\t%s\n' "$path" "$version" "$state" "$link"
		continue
	fi
	case $state in "NOT CHECKED" | GONE) echo "$path: $state, stays. $link" >&2 ;; esac
	[ -n "$new_url" ] || continue
	if [ -z "$new_hash" ]; then
		get -m 300 -L -o "$work/download" "$new_url" || {
			echo "$path: download of $new_url failed, stays" >&2
			continue
		}
		new_hash=$(sha512sum < "$work/download" | cut -d' ' -f1)
	fi
	# url is last field ∴ columns stay
	awk -v hash="$hash" -v url="$url" -v new_hash="$new_hash" -v new_url="$new_url" '
		index($0, hash) == 1 && substr($0, length($0) - length(url) + 1) == url {
			$0 = new_hash substr($0, length(hash) + 1, length($0) - length(hash) - length(url)) new_url
		}
		{ print }' "$work/new" > "$work/new.tmp"
	mv "$work/new.tmp" "$work/new"
	echo "$path: $version > $new_version"
done < "$work/lines"

if [ "$mode" = update ]; then
	cat "$work/new" > "$manifest"
	[ ! -d "${manifest%/*}/minecraft/world/datapacks/server" ] || sh "${0%/*}/mc-server-pack.sh" "$manifest"
fi
