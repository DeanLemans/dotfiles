#!/bin/sh
# main pc, by mc-files.sh update: server pack parts made from other packs. packs load by name ∴ it wins from all before "server"
# ⚠ world w/ this pack already in it: packs added later load after it, whatever name. then in console, nobody online:
#   datapack disable "file/server", datapack enable "file/server" last, restart
# - loot tables matcha + 5555ff-lib both replace: matchas + lib pools w/o vanilla copy
# - frost_walker + piglin_bartering: matchas + head parts of mob-heads-powers
# - mob-heads-powers: head off = matchas Hearts, not always 10 hearts
# - heads w/ endless effects: max regeneration 1 + resistance 2, hearts only come back from food, sleep + potions
# - in_enchanting_table: non_treasure + enchantments of datapacks + vane
# - table costs: overpowered + strong of tags/enchantment/ in the server pack, rest only when their pack didnt set any
#   (min_cost base <= 1). vanes are in code ∴ patch-jar.java
# - [overpowered]/[strong] behind their names, for vanes a sed script ∵ names are in its resource pack (minecraft.scm)
# - overpowered_worn/count_all: 1 line per overpowered enchantment
# - matchas setup w/o dev messages, keeps Hearts on updates
# - matchas overworld + nether + 48 blocks build height (the_end isnt in matcha ∴ its file is vanilla + 48 by hand)
# format = matchas. fails when packs replace same file + it isnt merged here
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
: > "$work/priced"
: > "$work/merged"

# vanes enchantments are in its resource pack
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

# last wins: data/ + overlays for $format, in pack.mcmeta order
layers() { # name
	echo "$work/packs/$1"
	jq -r --argjson format "$format" '
		def major: if type == "array" then .[0] else . end | floor;
		.overlays.entries[]? | select((.min_format | major) <= $format and $format <= (.max_format | major))
		| .directory' "$work/packs/$1/pack.mcmeta" | while IFS= read -r directory; do
		echo "$work/packs/$1/$directory"
	done
}

# ∅ = none
effective() { # name path
	layers "$1" | while IFS= read -r layer; do
		[ ! -f "$layer/$2" ] || echo "$layer/$2"
	done | tail -n 1
}

rm -rf "$pack/data/minecraft/loot_table" "$pack/data/minecraft/tags/enchantment/in_enchanting_table.json" \
	"$pack/data/matcha/function/setup" "$pack"/data/*/enchantment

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
	# lib pool w/ vanilla:<table> = vanilla copy, matchas table replaces it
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
	# strider head effect: frost walker on lava
	jq --tab -n --slurpfile matcha "$(effective matcha-flavoured "$path")" --slurpfile heads "$(effective mob-heads-powers "$path")" '
		[$heads[0].effects["minecraft:location_changed"][] | select(tostring | contains("minecraft:player_head"))] as $added
		| if ($heads[0].effects | keys) != ($matcha[0].effects | keys) or $added == [] then
		    error("mob-heads-powers frost_walker: not matchas effects + head ones")
		  else $matcha[0] | .effects["minecraft:location_changed"] += $added end' > "$pack/$path"
	echo "$path" >> "$work/merged"
	merged=$((merged + 1))

	path=data/minecraft/loot_table/gameplay/piglin_bartering.json
	mkdir -p "$pack/${path%/*}"
	# piglins w/ head power barter from lib pool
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

	rm -rf "$pack/data/mob_heads_powers"
	(cd "$work/packs/mob-heads-powers" && grep -rl 'max_health base set 20$' data) > "$work/heads" || {
		echo "mc-server-pack: mob-heads-powers doesnt reset max_health to 20 anymore" >&2
		exit 1
	}
	while IFS= read -r path; do
		mkdir -p "$pack/${path%/*}"
		sed 's|^attribute @s max_health base set 20$|execute if score @s Hearts matches 1.. run function matcha:mechanics/heart_container/set_max_hp|' \
			"$work/packs/mob-heads-powers/$path" > "$pack/$path"
	done < "$work/heads"

	# "infinite 1" = level 2
	(cd "$work/packs/mob-heads-powers" && grep -rlE 'effect give @s (regeneration infinite [1-9]|resistance infinite [2-9])' \
		data/mob_heads_powers/function/app/equip) > "$work/heads" || {
		echo "mc-server-pack: no strong regeneration/resistance in mob-heads-powers anymore" >&2
		exit 1
	}
	while IFS= read -r path; do
		mkdir -p "$pack/${path%/*}"
		sed 's/@s regeneration infinite [0-9]*/@s regeneration infinite 0/; s/@s resistance infinite [0-9]*/@s resistance infinite 1/' \
			"$work/packs/mob-heads-powers/$path" > "$pack/$path"
	done < "$work/heads"
fi

# only last loaded counts. ok = merged above/5555ff-lib placeholder its jodek pack fills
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

for tag in overpowered strong; do
	jq -r '.values[]' "$pack/data/server/tags/enchantment/$tag.json" > "$work/$tag"
done

# minecraft ones are in non_treasure/treasure on purpose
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
			# unused copy of frost walker w/ same name
			mob_heads_powers:lava_walker) continue ;;
		esac
		echo "$namespace:${id%.json}" >> "$work/enchantments"
		file=$(effective "$name" "$path")
		# = levels in the table: about the 30 option only, ~20 up, ~10 up
		if grep -qxF -- "$namespace:${id%.json}" "$work/overpowered"; then
			cost=30 weight=1 anvil=8 tag=overpowered color=red
		elif grep -qxF -- "$namespace:${id%.json}" "$work/strong"; then
			cost=20 weight=1 anvil=4 tag=strong color=gold
		elif [ "$(jq '.min_cost.base <= 1' "$file")" = true ]; then
			cost=10 weight=2 anvil=2 tag="" color=""
		else
			continue
		fi
		mkdir -p "$pack/${path%/*}"
		jq --tab --argjson cost "$cost" --argjson weight "$weight" --argjson anvil "$anvil" \
			--arg tag "$tag" --arg color "$color" '
			.min_cost = {base: $cost, per_level_above_first: 5} | .max_cost = {base: 70, per_level_above_first: 0}
			| .weight = $weight | .anvil_cost = $anvil
			| if $tag == "" then . else .description = {text: "", extra: [.description, {text: " [\($tag)]", color: $color}]} end' "$file" > "$pack/$path"
		echo "$path" >> "$work/priced"
	done
done
# vane registers enchantments in code ∴ read from lang file. EnchantmentTakeOff = take_off
jq -r 'keys[] | capture("^vane_enchantments\\.Enchantment(?<name>[A-Za-z]+)\\.Name$").name' \
	"$work/packs/vane-resourcepack/assets/vane_enchantments/lang/en_us.json" |
	sed 's/\([a-z]\)\([A-Z]\)/\1_\2/g' | tr '[:upper:]' '[:lower:]' | sed 's/^/vane_enchantments:/' >> "$work/enchantments"
grep -q '^vane_enchantments:' "$work/enchantments" || {
	echo "mc-server-pack: no vane enchantments in its lang file" >&2
	exit 1
}
# game drops the whole tag when 1 is missing
for tag in overpowered strong; do
	! grep -vxF -f "$work/enchantments" "$work/$tag" >&2 || {
		echo "mc-server-pack: ^ in $tag.json, no such enchantment" >&2
		exit 1
	}
done
# vane_enchantments:take_off = EnchantmentTakeOff
awk -F: '$1 == "vane_enchantments" {
	name = ""
	count = split($2, words, "_")
	for (i = 1; i <= count; i++) name = name toupper(substr(words[i], 1, 1)) substr(words[i], 2)
	tag = FILENAME
	sub(/.*\//, "", tag)
	printf "s/\\(\"vane_enchantments\\.Enchantment%s\\.Name\": *\"[^\"]*\\)\"/\\1 \\\\u00a7%s[%s]\"/\n", name, tag == "strong" ? "6" : "c", tag
}' "$work/overpowered" "$work/strong" > "${manifest%/*}/vane-names.sed"
mkdir -p "$pack/data/server/function/overpowered_worn"
sed 's|.*|function server:overpowered_worn/count {enchantment:"&"}|' "$work/overpowered" \
	> "$pack/data/server/function/overpowered_worn/count_all.mcfunction"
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
# matcha update = it saves max health as Hearts, w/ overpowered_worn or a mob head on thats wrong forever
function=data/matcha/function/setup/scoreboard/player_setup.mcfunction
mkdir -p "$pack/${function%/*}"
tr -d '\r' < "$(effective matcha-flavoured "$function")" |
	sed 's/^execute store result score @s Hearts/execute unless score @s Hearts matches 1.. store result score @s Hearts/' > "$pack/$function"
grep -q 'unless score @s Hearts' "$pack/$function" || {
	echo "mc-server-pack: matchas player_setup doesnt store Hearts anymore" >&2
	exit 1
}

mkdir -p "$pack/data/minecraft/dimension_type"
for dimension in overworld the_nether; do
	# has to be x16. ⚠ lowering it later deletes blocks above. nether keeps logical_height ∴ no portals/chorus onto the roof
	jq --tab '.height += 48 | if .has_ceiling then . else .logical_height = .height end' \
		"$(effective matcha-flavoured "data/minecraft/dimension_type/$dimension.json")" \
		> "$pack/data/minecraft/dimension_type/$dimension.json"
done

# packs after "server" win from it ∴ its version does nothing
(cd "$pack" && find data -type f | grep -v '^data/[^/]*/tags/') > "$work/own"
LC_ALL=C awk 'NR == FNR { own[$1]; next } $1 > "server" && $2 in own { print $2 ": " $1 }' "$work/own" "$work/files" > "$work/late"
[ ! -s "$work/late" ] || {
	echo "mc-server-pack: these packs load after the server pack, its file does nothing:" >&2
	cat "$work/late" >&2
	exit 1
}

{
	echo "# made by guix/server/mc-server-pack.sh from these zips (sha512 path)"
	cat "$work/made-from"
} > "$pack/made-from.txt"
echo "format $format: $merged merged files, $(sort -u "$work/enchantments" | wc -l) enchantments in the table," \
	"$(wc -l < "$work/priced") w/ own costs"
