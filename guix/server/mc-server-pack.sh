#!/bin/sh
# main pc, run by mc-files.sh update. writes the parts of the server pack that come from other packs,
# the server pack loads after them ∴ wins:
# - loot tables matcha + 5555ff-lib both replace: matchas table + the lib pools w/o its copy of vanilla
# - minecraft:in_enchanting_table: non_treasure + every enchantment of the datapacks + vane
# - enchantments w/ max_cost base <= 1 get base 15, else the table never offers them
# - matchas setup functions w/o the tellraw @a dev messages
# data pack format = the one matcha is made for (picks the overlays that apply). made-from.txt = the zips
# it was made from, tests/minecraft-files_test.sh fails when the manifest has others
set -eu
manifest=${1:-}
[ -f "$manifest" ] || {
	echo "usage: mc-server-pack.sh <minecraft-files.txt>" >&2
	exit 1
}
pack=${manifest%/*}/minecraft/world/datapacks/server
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/packs"
: > "$work/fixed"

# every enabled datapack + vane (its enchantments are in its resource pack)
grep -v '^#' "$manifest" | awk '$2 ~ /^world\/datapacks\/[^\/]+\.zip$/ || $2 == "resourcepack/vane.zip"' > "$work/zips"
while read -r hash path url; do
	name=${path##*/}
	name=${name%.zip}
	[ "$path" != resourcepack/vane.zip ] || name=vane-resourcepack
	curl -fsSL -A mc-files -o "$work/$name.zip" "$url"
	[ "$(sha512sum "$work/$name.zip" | cut -d' ' -f1)" = "$hash" ] || {
		echo "mc-server-pack: $url isnt the sha512 in $manifest" >&2
		exit 1
	}
	unzip -q "$work/$name.zip" -d "$work/packs/$name"
	echo "$hash $path" >> "$work/made-from"
done < "$work/zips"
for name in matcha-flavoured 5555ff-lib vane-resourcepack; do
	[ -d "$work/packs/$name" ] || {
		echo "mc-server-pack: no $name in $manifest" >&2
		exit 1
	}
done

format=$(jq -r '
	def major: if type == "array" then .[0] else . end | floor;
	if (.pack.min_format | major) == (.pack.max_format | major) then .pack.max_format | major
	else error("matcha isnt made for one data pack format") end' "$work/packs/matcha-flavoured/pack.mcmeta")

# folders that count, last wins: data/ + the overlays for $format, in pack.mcmeta order
layers() { # name
	echo "$work/packs/$1"
	jq -r --argjson format "$format" '
		def major: if type == "array" then .[0] else . end | floor;
		.overlays.entries[]? | select((.min_format | major) <= $format and $format <= (.max_format | major))
		| .directory' "$work/packs/$1/pack.mcmeta" | while IFS= read -r directory; do
		echo "$work/packs/$1/$directory"
	done
}

# the file of path that counts, empty = none
effective() { # name path
	layers "$1" | while IFS= read -r layer; do
		[ ! -f "$layer/$2" ] || echo "$layer/$2"
	done | tail -n 1
}

rm -rf "$pack/data/minecraft/loot_table" "$pack/data/minecraft/tags/enchantment/in_enchanting_table.json" \
	"$pack/data/matcha/function/setup" "$pack"/data/*/enchantment

# every loot table the lib replaces
layers 5555ff-lib | while IFS= read -r layer; do
	[ ! -d "$layer/data/minecraft/loot_table" ] || (cd "$layer" && find data/minecraft/loot_table -name '*.json')
done | sort -u > "$work/tables"
merged=0
while IFS= read -r path; do
	matcha=$(effective matcha-flavoured "$path")
	[ -n "$matcha" ] || continue
	table=${path#data/minecraft/loot_table/}
	table=${table%.json}
	mkdir -p "$pack/${path%/*}"
	# the lib pool w/ vanilla:<table> is its vanilla copy, matchas table stands in for it
	jq --tab -n --slurpfile matcha "$matcha" --slurpfile lib "$(effective 5555ff-lib "$path")" --arg vanilla "vanilla:$table" '
		def is_vanilla: [.entries[]?] == [{type: "minecraft:loot_table", value: $vanilla}];
		$lib[0] as $lib
		| if ($lib | keys - ["type", "pools", "random_sequence"]) != [] then error("lib \($vanilla): unknown keys")
		  elif ([$lib.pools[] | select(is_vanilla)] | length) != 1 then error("lib \($vanilla): not one vanilla pool")
		  else $matcha[0] | .pools = (.pools // []) + [$lib.pools[] | select(is_vanilla | not)] end' \
		> "$pack/$path"
	merged=$((merged + 1))
done < "$work/tables"

# enchantments of the datapacks, minecraft ones are in non_treasure or are treasure on purpose
for unzipped in "$work/packs"/*; do
	name=${unzipped##*/}
	[ "$name" != vane-resourcepack ] || continue
	layers "$name" | while IFS= read -r layer; do
		[ ! -d "$layer/data" ] || (cd "$layer" && find data -name '*.json' | grep '^data/[^/]*/enchantment/')
	done | sort -u | while IFS= read -r path; do
		namespace=${path#data/}
		namespace=${namespace%%/*}
		[ "$namespace" != minecraft ] || continue
		id=${path#data/"$namespace"/enchantment/}
		echo "$namespace:${id%.json}" >> "$work/enchantments"
		file=$(effective "$name" "$path")
		# max_cost base <= 1 is under the 1 level table cost
		if [ "$(jq '.max_cost.base <= 1' "$file")" = true ]; then
			mkdir -p "$pack/${path%/*}"
			jq --tab '.max_cost.base = 15' "$file" > "$pack/$path"
			echo "$path" >> "$work/fixed"
		fi
	done
done
# vane registers its enchantments in code, its lang file has every one: EnchantmentTakeOff = take_off
jq -r 'keys[] | capture("^vane_enchantments\\.Enchantment(?<name>[A-Za-z]+)\\.Name$").name' \
	"$work/packs/vane-resourcepack/assets/vane_enchantments/lang/en_us.json" |
	sed 's/\([a-z]\)\([A-Z]\)/\1_\2/g' | tr '[:upper:]' '[:lower:]' | sed 's/^/vane_enchantments:/' >> "$work/enchantments"
grep -q '^vane_enchantments:' "$work/enchantments" || {
	echo "mc-server-pack: no vane enchantments in its lang file" >&2
	exit 1
}
mkdir -p "$pack/data/minecraft/tags/enchantment"
sort -u "$work/enchantments" | jq --tab -R -n '{replace: true, values: (["#minecraft:non_treasure"] + [inputs])}' \
	> "$pack/data/minecraft/tags/enchantment/in_enchanting_table.json"

mkdir -p "$pack/data/matcha/function/setup"
for function in load update_this_player; do
	file=$(effective matcha-flavoured "data/matcha/function/setup/$function.mcfunction")
	grep -q 'tellraw @a' "$file" || {
		echo "mc-server-pack: no tellraw @a in matchas $function, check if it still has dev messages" >&2
		exit 1
	}
	tr -d '\r' < "$file" | grep -v 'tellraw @a' > "$pack/data/matcha/function/setup/$function.mcfunction"
done

{
	echo "# made by guix/server/mc-server-pack.sh from these zips (sha512 path)"
	cat "$work/made-from"
} > "$pack/made-from.txt"
echo "format $format: $merged loot tables, $(sort -u "$work/enchantments" | wc -l) enchantments in the table," \
	"$(wc -l < "$work/fixed") max_cost fixes"
