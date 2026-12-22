#!/bin/sh
# main pc, run by mc-files.sh update. writes the parts of the server pack that come from other packs,
# the server pack loads after them ∴ wins:
# - loot tables matcha + 5555ff-lib both replace: matchas table + the lib pools w/o its copy of vanilla
# - frost_walker + piglin_bartering matcha + mob-heads-powers both replace: matchas + the head parts
# - minecraft:in_enchanting_table: non_treasure + every enchantment of the datapacks + vane
# - enchantments w/ max_cost base <= 1 get base 15, else the table never offers them
# - matchas setup functions w/o the tellraw @a dev messages
# data pack format = the one matcha is made for (picks the overlays that apply). made-from.txt = the zips
# it was made from, tests/minecraft-files_test.sh fails when the manifest has others. fails when packs
# replace the same file + it doesnt merge it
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
: > "$work/merged"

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
	echo "$path" >> "$work/merged"
	merged=$((merged + 1))
done < "$work/tables"

if [ -d "$work/packs/mob-heads-powers" ]; then
	path=data/minecraft/enchantment/frost_walker.json
	mkdir -p "$pack/${path%/*}"
	# + the strider head effect: frost walker on lava
	jq --tab -n --slurpfile matcha "$(effective matcha-flavoured "$path")" --slurpfile heads "$(effective mob-heads-powers "$path")" '
		[$heads[0].effects["minecraft:location_changed"][] | select(tostring | contains("minecraft:player_head"))] as $added
		| if ($heads[0].effects | keys) != ($matcha[0].effects | keys) or $added == [] then
		    error("mob-heads-powers frost_walker: not matchas effects + head ones")
		  else $matcha[0] | .effects["minecraft:location_changed"] += $added end' > "$pack/$path"
	echo "$path" >> "$work/merged"
	merged=$((merged + 1))

	path=data/minecraft/loot_table/gameplay/piglin_bartering.json
	mkdir -p "$pack/${path%/*}"
	# piglins it tags (head power) barter from its pool instead of the normal one
	jq --tab -n --slurpfile matcha "$(effective matcha-flavoured "$path")" --slurpfile heads "$(effective mob-heads-powers "$path")" '
		[$heads[0].pools[] | select(.condition.type == "minecraft:inverted")] as $normal
		| [$heads[0].pools[] | select(.condition.type == "minecraft:entity_properties")] as $tagged
		| if ($heads[0].pools | length) != 2 or ($normal | length) != 1 or ($tagged | length) != 1
		    or $normal[0].condition.term != $tagged[0].condition then
		    error("mob-heads-powers piglin_bartering: not 1 normal + 1 tagged pool")
		  elif [$matcha[0].pools[] | select(has("condition") or has("conditions"))] != [] then
		    error("matcha piglin_bartering: has pool conditions")
		  else $matcha[0] | .pools = [.pools[] | .condition = $normal[0].condition] + $tagged end' > "$pack/$path"
	echo "$path" >> "$work/merged"
	merged=$((merged + 1))
fi

# a file in more than one pack: only the last loaded counts. ok = merged above or a 5555ff-lib placeholder
# (not minecraft:) its jodek pack fills
for unzipped in "$work/packs"/*; do
	name=${unzipped##*/}
	[ "$name" != vane-resourcepack ] || continue
	layers "$name" | while IFS= read -r layer; do
		[ ! -d "$layer/data" ] || (cd "$layer" && find data -type f | grep -v '^data/[^/]*/tags/')
	done | sort -u | sed "s|^|$name |"
done > "$work/files"
awk '{ packs[$2] = packs[$2] " " $1; count[$2]++ } END { for (path in count) if (count[path] > 1) print path, count[path] packs[path] }' \
	"$work/files" | sort | while read -r path count packs; do
	! grep -qxF -- "$path" "$work/merged" || continue
	case "$path $packs " in data/minecraft/*) ;; *" 5555ff-lib "*) [ "$count" -gt 2 ] || continue ;; esac
	echo "$path: $packs"
done > "$work/conflicts"
[ ! -s "$work/conflicts" ] || {
	echo "mc-server-pack: packs replace the same file, only the last loaded counts. merge it in mc-server-pack.sh:" >&2
	cat "$work/conflicts" >&2
	exit 1
}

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
		case $namespace:${id%.json} in
			# unused copy of frost walker, w/ its name
			mob_heads_powers:lava_walker) continue ;;
		esac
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
echo "format $format: $merged merged files, $(sort -u "$work/enchantments" | wc -l) enchantments in the table," \
	"$(wc -l < "$work/fixed") max_cost fixes"
