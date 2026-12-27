#!/bin/sh
# main pc, by mc-files.sh update: makes the whole server-generated pack from other packs, never edit that by hand.
# by hand = server pack next to it, a file is only in 1 of both.
# packs load by name ∴ both win from all before "server"
# ⚠ world w/ these packs already in it: packs added later load after them, whatever name. then in console, nobody online:
#   datapack disable + enable "file/server", same for "file/server-generated", restart
# - loot tables matcha + 5555ff-lib both replace: matchas + lib pools w/o vanilla copy
# - name tags drop from matchas sheep, creakings + wither skeletons too, lib doesnt have those
# - frost_walker + piglin_bartering: matchas + head parts of mob-heads-powers
# - mob-heads-powers: head off = matchas Hearts, not always 10 hearts
# - heads w/ endless effects: max regeneration 1 + resistance 2, else food + potions are useless
# - in_enchanting_table: non_treasure + enchantments of datapacks + vane
# - table costs: overpowered + strong of tags/enchantment/ in the server pack, rest only when their pack didnt set any
#   (min_cost base <= 1). vanes are in code ∴ patch-jar.java
# - [overpowered]/[strong] behind their names, for vanes a sed script ∵ names are in its resource pack (minecraft.scm)
# - overpowered_worn/count_all: 1 line per overpowered + strong enchantment
# - matchas setup w/o dev messages, keeps Hearts on updates
# - blast furnace + mud kiln: 2x as fast
# - blast furnace: 2 per raw ore, gear stays 1. mud kiln: 2 glass, bricks, charcoal. adamant tools too, they smelt while mining
# - furnace: smelts like vanilla, 1 each + half as fast. matcha removes those recipes, vanilla crafting ones are by hand in
#   recipe/vanilla. matcha has other things in some vanilla items (cookie = cheese) ∴ not always same item
# - redstone: ores (fossil + sulfur deposit in matcha) + witches drop it like vanilla, next to matchas drops.
#   block > dust is by hand in recipe/vanilla
# - zombies drop rotten flesh + iron, blazes blaze rods, next to matchas drops
# - village chests: vanilla by hand in loot_table/chests/village ∵ matcha empties them
# - days: 2.75x vanilla (55 min), matcha has 3x. sleeping counts in same ticks
# - cooked food (1 ingredient): good effects last 3x as long, healing stays. golden ones are long already
# - recipe_unlocks: recipes no advancement puts in the recipe book, got w/ any item its made of. join counts whats in inventory,
#   backpack + chests count when taken out
# - new_meal/* + meal_eaten + different_meals/all: matcha food that heals 3 hearts or more
# - matchas overworld + nether + 48 blocks build height (the_end isnt in matcha ∴ its file is vanilla + 48 by hand)
# format = matchas. fails when packs replace same file + it isnt merged here
set -eu
set -o pipefail
manifest=${1:-}
[ -f "$manifest" ] || {
	echo "usage: mc-server-pack.sh <minecraft-files.txt>" >&2
	exit 1
}
hand=${manifest%/*}/files/world/datapacks/server
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# replaces the old one when everything worked
pack=$work/generated
mkdir "$work/packs" "$pack"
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

# mobs matcha replaces + lib has no table for (sheep: only per color, matcha doesnt use those)
if [ -d "$work/packs/name-tag-drops" ]; then
	layers matcha-flavoured | while IFS= read -r layer; do
		[ ! -d "$layer/data/minecraft/loot_table/entities" ] || (cd "$layer" && find data/minecraft/loot_table/entities -name '*.json')
	done | sort -u | grep -vxF -f "$work/tables" > "$work/unhooked" || :
	while IFS= read -r path; do
		mkdir -p "$pack/${path%/*}"
		jq --tab '.pools += [{rolls: 1, entries: [{type: "minecraft:loot_table", value: "name_tag_drops:name_tag"}]}]' \
			"$(effective matcha-flavoured "$path")" > "$pack/$path"
	done < "$work/unhooked"
fi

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
		[ ! -d "$layer/data" ] || (cd "$layer" && find data -type f | sed '/^data\/[^/]*\/tags\//d')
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
	jq -r '.values[]' "$hand/data/server/tags/enchantment/$tag.json" > "$work/$tag"
done

# minecraft ones are in non_treasure/treasure on purpose
for unzipped in "$work/packs"/*; do
	name=${unzipped##*/}
	[ "$name" != vane-resourcepack ] || continue
	layers "$name" | while IFS= read -r layer; do
		[ ! -d "$layer/data" ] || (cd "$layer" && find data -name '*.json' | sed -n '/^data\/[^/]*\/enchantment\//p')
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
}' "$work/overpowered" "$work/strong" > "$work/vane-names.sed"
mkdir -p "$pack/data/server/function/overpowered_worn"
{
	sed 's|.*|function server:overpowered_worn/count {enchantment:"&"}|' "$work/overpowered"
	sed 's|.*|execute if items entity @s armor.* *[minecraft:enchantments~[{enchantments:"&"}]] run scoreboard players add @s overpowered_worn 1|' "$work/strong"
} > "$pack/data/server/function/overpowered_worn/count_all.mcfunction"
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

# matchas are as slow as a normal furnace
layers matcha-flavoured | while IFS= read -r layer; do
	[ ! -d "$layer/data/matcha/recipe" ] ||
		(cd "$layer" && grep -rlE '"minecraft:(blasting|smoking)"' data/matcha/recipe)
done | sort -u > "$work/cooking"
while IFS= read -r path; do
	mkdir -p "$pack/${path%/*}"
	jq --tab '.cookingtime /= 2' "$(effective matcha-flavoured "$path")" > "$pack/$path"
done < "$work/cooking"
matcha_recipe() { # path under recipe/, reads the faster one
	file=$pack/data/matcha/recipe/$1.json
	[ -f "$file" ] || {
		echo "mc-server-pack: matcha has no recipe $1 anymore" >&2
		exit 1
	}
	cp "$file" "$work/recipe"
}
mkdir -p "$pack/data/server/recipe/blast"
for recipe in kiln/charcoal kiln/glass_from_smoking_sand kiln/glass_from_smoking_quartz kiln/brick_from_smoking_clay_ball \
	blast/silver_from_blasting_raw_silver blast/iron_block_from_blasting_raw_iron_block \
	blast/gold_block_from_blasting_raw_gold_block blast/copper_block_from_blasting_raw_copper_block; do
	matcha_recipe "$recipe"
	jq --tab '.result.count = 2' "$work/recipe" > "$pack/data/matcha/recipe/$recipe.json"
done
# 2 recipes w/ same ingredient: first path wins ∴ blast/, else vanillas iron_ingot_from_blasting_raw_iron does.
# matcha has raw ore + gear in 1 recipe. chainmail helmet + boots would give more iron than they cost
for metal in iron gold copper; do
	recipe=blast/${metal}_ingot_from_blasting_${metal}_materials
	matcha_recipe "$recipe"
	jq --tab --arg raw "minecraft:raw_$metal" '
		if any(.ingredient[]; . == $raw) then .ingredient = $raw | .result.count = 2
		else error("matcha: no \($raw) in its blast recipe") end' "$work/recipe" > "$pack/data/server/recipe/blast/raw_$metal.json"
	jq --tab --arg raw "minecraft:raw_$metal" '.ingredient -= [$raw, "minecraft:chainmail_helmet", "minecraft:chainmail_boots"]' \
		"$work/recipe" > "$pack/data/matcha/recipe/$recipe.json"
done
# no ingredient here that matchas furnace recipes also use, first path would win.
# not here: food + netherrack (matcha has them), emerald + redstone_ore (silver + fossil in matcha), ancient debris
mkdir -p "$pack/data/server/recipe/furnace"
furnace_recipe() { # result xp ingredients as json
	jq --tab -n --arg result "$1" --argjson xp "$2" --argjson ingredient "$3" '{type: "minecraft:smelting", category: "blocks",
		cookingtime: 200, experience: $xp, ingredient: $ingredient, result: {id: "minecraft:\($result)"}, show_notification: false}' \
		> "$pack/data/server/recipe/furnace/$1.json"
}
# prismarine_shard + crystals = raw silver + silver, vindicator_spawn_egg = raw diamond
# lapis_ore = quartz deposit, nether_quartz + deepslate_redstone_ore = sulfur ones, thats what they drop too
while read -r result xp ingredients; do
	furnace_recipe "$result" "$xp" "$(echo "$ingredients" | jq -R 'split(" ") | map("minecraft:" + .)')"
done << 'EOF'
iron_ingot 0.7 raw_iron iron_ore deepslate_iron_ore
gold_ingot 1 raw_gold gold_ore deepslate_gold_ore nether_gold_ore
copper_ingot 0.7 raw_copper copper_ore deepslate_copper_ore
prismarine_crystals 1 prismarine_shard
diamond 1 vindicator_spawn_egg diamond_ore deepslate_diamond_ore
coal 0.1 coal_ore deepslate_coal_ore
lapis_lazuli 0.2 deepslate_lapis_ore
quartz 0.2 lapis_ore
gunpowder 0.2 nether_quartz_ore deepslate_redstone_ore
glass 0.1 sand red_sand
stone 0.1 cobblestone
smooth_stone 0.1 stone
deepslate 0.1 cobbled_deepslate
smooth_basalt 0.1 basalt
smooth_quartz 0.1 quartz_block
smooth_sandstone 0.1 sandstone
smooth_red_sandstone 0.1 red_sandstone
cracked_stone_bricks 0.1 stone_bricks
cracked_deepslate_bricks 0.1 deepslate_bricks
cracked_deepslate_tiles 0.1 deepslate_tiles
cracked_nether_bricks 0.1 nether_bricks
cracked_polished_blackstone_bricks 0.1 polished_blackstone_bricks
brick 0.3 clay_ball
terracotta 0.35 clay
EOF
for color in white orange magenta light_blue yellow lime pink gray light_gray cyan purple blue brown green red black; do
	furnace_recipe "${color}_glazed_terracotta" 0.1 "\"minecraft:${color}_terracotta\""
done
# old gear, blast furnace gives a whole ingot
for metal in iron gold copper; do
	furnace_recipe "${metal}_nugget" 0.1 "$(jq .ingredient "$pack/data/matcha/recipe/blast/${metal}_ingot_from_blasting_${metal}_materials.json")"
done
# same drop again, silk touch still goes first. not nether gold: smelting its nuggets gives less anyway
mkdir -p "$pack/data/minecraft/loot_table/blocks"
layers matcha-flavoured | while IFS= read -r layer; do
	[ ! -d "$layer/data/minecraft/loot_table/blocks" ] ||
		(cd "$layer" && grep -rl 'matcha:adamant_tool' data/minecraft/loot_table/blocks)
done | sort -u | grep -v '/nether_gold_ore\.json$' > "$work/smelting"
while IFS= read -r path; do
	jq --tab --arg path "$path" '
		(.pools[0].entries[0].children | map(.condition | tostring | contains("matcha:adamant_tool")) | index(true)) as $smelted
		| if $smelted == null then error("matcha \($path): adamant drop isnt where it was") else . end
		| .pools[0].entries[0].children[$smelted].name as $name
		| if ["iron_ingot", "gold_ingot", "copper_ingot", "prismarine_crystals", "iron_block", "gold_block",
		    "copper_block", "glass", "charcoal"] | index($name | ltrimstr("minecraft:")) then
		    .pools += [.pools[0] | .entries[0].children |= (.[:$smelted] | map({type: "minecraft:empty", condition})) + [.[$smelted]]]
		  else empty end' "$(effective matcha-flavoured "$path")" > "$work/doubled"
	[ ! -s "$work/doubled" ] || cp "$work/doubled" "$pack/$path"
done < "$work/smelting"
# silk touch gives only the ore
for ore in redstone_ore deepslate_redstone_ore; do
	path=data/minecraft/loot_table/blocks/$ore.json
	jq --tab --arg path "$path" '
		if [.pools[].entries[].children | length] != [2] or (.pools[0].entries[0].children[0].condition | tostring | contains("minecraft:silk_touch") | not)
		then error("matcha \($path): not silk touch + 1 drop") else . end
		| .pools += [.pools[0] | .entries[0].children |= [(.[0] | {type: "minecraft:empty", condition}), {
			type: "minecraft:item", name: "minecraft:redstone", modifier: {type: "minecraft:sequence", functions: [
				{type: "minecraft:set_count", count: {type: "minecraft:uniform", min: 4, max: 5}},
				({type: "minecraft:apply_bonus", enchantment: ("minecraft:fortune", "matcha:electrum_tool"),
					formula: "minecraft:uniform_bonus_count", parameters: {bonusMultiplier: 1}})]}}]]' \
		"$(effective matcha-flavoured "$path")" > "$pack/$path"
done
# same as its glowstone
path=data/minecraft/loot_table/entities/witch.json
jq --tab '
	[.pools[] | select([.entries[].name] == ["minecraft:glowstone_dust"])] as $glowstone
	| if ($glowstone | length) != 1 then error("witch: not 1 glowstone pool") else . end
	| .pools += ($glowstone | map(.entries[0].name = "minecraft:redstone"))' "$pack/$path" > "$work/witch"
cp "$work/witch" "$pack/$path"
# matcha uses rotten flesh for glow berry mash + turns all w/o version 1 into it when held. own name + picture ∴ (minecraft.scm)
path=data/minecraft/loot_table/entities/zombie.json
jq --tab '
	[.pools[0].condition.terms[]? | select(tostring | contains("NoDrops"))] as $drops
	| if ($drops | length) != 1 then error("zombie: no NoDrops condition in first pool") else . end
	| .pools += [
		{rolls: 1, condition: $drops[0], entries: [{type: "minecraft:item", name: "minecraft:rotten_flesh",
			modifier: {type: "minecraft:sequence", functions: [
				{type: "minecraft:set_count", count: {type: "minecraft:uniform", min: 0, max: 2}},
				{type: "minecraft:enchanted_count_increase", enchantment: "minecraft:looting", count: {type: "minecraft:uniform", min: 0, max: 1}},
				{type: "minecraft:set_components", components: {"minecraft:item_name": "Rotten Flesh",
					"minecraft:item_model": "server:rotten_flesh", "minecraft:custom_data": {version: 1}}}]}}]},
		{rolls: 1, entries: [{type: "minecraft:item", name: "minecraft:iron_ingot"}],
			condition: {type: "minecraft:all_of", terms: [$drops[0], {type: "minecraft:killed_by_player"},
				{type: "minecraft:random_chance_with_enchanted_bonus", enchantment: "minecraft:looting", unenchanted_chance: 0.025,
					enchanted_chance: {type: "minecraft:linear", base: 0.035, per_level_above_first: 0.01}}]}}]' "$pack/$path" > "$work/zombie"
cp "$work/zombie" "$pack/$path"
# blaze rod = stabilized estus in matcha, same components as crafted ones ∴ they stack
path=data/minecraft/loot_table/entities/blaze.json
jq --tab --slurpfile crafted "$(effective matcha-flavoured data/matcha/recipe/crafting/stabilised_estus.json)" '
	if $crafted[0].result.id != "minecraft:blaze_rod" then error("matchas stabilised_estus isnt a blaze rod") else . end
	| .pools += [{rolls: 1, condition: {type: "minecraft:killed_by_player"}, entries: [{type: "minecraft:item", name: "minecraft:blaze_rod",
		modifier: {type: "minecraft:sequence", functions: [
			{type: "minecraft:set_count", count: {type: "minecraft:uniform", min: 0, max: 1}},
			{type: "minecraft:enchanted_count_increase", enchantment: "minecraft:looting", count: {type: "minecraft:uniform", min: 0, max: 1}},
			{type: "minecraft:set_components", components: $crafted[0].result.components}]}}]}]' "$pack/$path" > "$work/blaze"
cp "$work/blaze" "$pack/$path"

# regeneration 3 heals 1 heart per 24 ticks
mkdir -p "$pack/data/server/advancement/new_meal"
layers matcha-flavoured | while IFS= read -r layer; do
	[ ! -d "$layer/data/matcha/recipe" ] || find "$layer/data/matcha/recipe" -name '*.json'
done | while IFS= read -r file; do
	jq -r '.result.components? // {} | select(any(."minecraft:consumable".on_consume_effects[]?.effects[]?;
		.id == "minecraft:regeneration" and .amplifier == 2 and .show_icon == false and .duration >= 72))
		| ."minecraft:item_model"' "$file"
done | sort -u > "$work/meals"
[ "$(wc -l < "$work/meals")" -ge 20 ] || {
	echo "mc-server-pack: less than 20 meals in matcha, different_meals/20 needs 20" >&2
	exit 1
}
while IFS= read -r meal; do
	jq --tab -n --arg meal "$meal" '{
		criteria: {eaten: {trigger: "minecraft:consume_item", conditions: {item: {components: {"minecraft:item_model": $meal}}}}},
		rewards: {function: "server:new_meal"}}' > "$pack/data/server/advancement/new_meal/${meal#*:}.json"
done < "$work/meals"
jq --tab -R -n '[inputs] | {
	criteria: (map({key: ., value: {trigger: "minecraft:consume_item",
		conditions: {item: {components: {"minecraft:item_model": .}}}}}) | from_entries),
	requirements: [.],
	rewards: {function: "server:meal_eaten"}}' "$work/meals" > "$pack/data/server/advancement/meal_eaten.json"
mkdir -p "$pack/data/server/advancement/different_meals"
jq --tab '(.criteria | keys) as $meals | {
	parent: "server:different_meals/20",
	display: {
		icon: {id: "minecraft:poisonous_potato", components: {"minecraft:item_model": "matcha:golden_apple_empanada"}},
		title: "ate the whole menu",
		description: "eat all \($meals | length) different meals that heal 3 hearts or more: dying never brings you below 12 hearts, 2 crystal hearts, 20 obols + 1000 xp",
		frame: "challenge"},
	criteria,
	requirements: ($meals | map([.])),
	rewards: {experience: 1000, function: "server:whole_menu_eaten", loot: ["matcha:advancement/crystal_heart_2", "matcha:advancement/obol_10", "matcha:advancement/obol_10"]}}' \
	"$pack/data/server/advancement/meal_eaten.json" > "$pack/data/server/advancement/different_meals/all.json"

# recipes, loot + what /updateitem makes of old ones have to stay the same, else they dont stack
layers matcha-flavoured | while IFS= read -r layer; do
	[ ! -d "$layer/data/matcha/recipe/food/campfire" ] || find "$layer/data/matcha/recipe/food/campfire" -name '*.json'
done | sed 's|.*/||; s|\.json$||' | grep -v golden | sort -u > "$work/cooked"
# typo in matcha, its loot table has the right name
! grep -qx brasied_warped_fungus "$work/cooked" || echo braised_warped_fungus >> "$work/cooked"
layers matcha-flavoured | while IFS= read -r layer; do
	for folder in matcha/recipe/food matcha/loot_table/food matcha_item/item_modifier/modify; do
		[ ! -d "$layer/data/$folder" ] || (cd "$layer" && find "data/$folder" -name '*.json')
	done
done | sort -u | while IFS= read -r path; do
	name=${path##*/}
	name=${name%.json}
	grep -qxF -- "${name%_from_*}" "$work/cooked" || continue
	jq --tab '
		def clock: (. / 20 | floor) as $seconds | "\($seconds / 60 | floor):\($seconds % 60 + 100 | tostring | .[1:])";
		def helps: (.id == "minecraft:regeneration" and .show_icon == false
			or IN(.id; "minecraft:weakness", "minecraft:poison", "minecraft:levitation")) | not;
		def effects: ."minecraft:consumable".on_consume_effects[]?.effects | arrays | .[] | select(helps);
		walk(if type == "object" and has("minecraft:consumable") and has("minecraft:lore") then
			([effects.duration] | unique) as $old
			| if $old == [] then .
			elif ($old | length) > 1 or (."minecraft:lore" | tostring | contains($old[0] | clock) | not)
			then error("cooked food: time in lore isnt the one of its effect")
			else effects.duration *= 3
				| (."minecraft:lore" | .. | strings) |= (split($old[0] | clock) | join($old[0] * 3 | clock)) end
		else . end)' "$(effective matcha-flavoured "$path")" > "$work/food"
	jq -e --slurpfile old "$(effective matcha-flavoured "$path")" '. == $old[0]' "$work/food" > /dev/null || {
		mkdir -p "$pack/${path%/*}"
		cp "$work/food" "$pack/$path"
		echo "$path"
	}
done > "$work/longer"
grep -q '/campfire/dried_kelp\.json$' "$work/longer" || {
	echo "mc-server-pack: dried kelp has no effect to make longer anymore" >&2
	exit 1
}

mkdir -p "$pack/data/minecraft/dimension_type"
for dimension in overworld the_nether; do
	# has to be x16. ⚠ lowering it later deletes blocks above. nether keeps logical_height ∴ no portals/chorus onto the roof
	jq --tab '.height += 48 | if .has_ceiling then . else .logical_height = .height end' \
		"$(effective matcha-flavoured "data/minecraft/dimension_type/$dimension.json")" \
		> "$pack/data/minecraft/dimension_type/$dimension.json"
done

# 72000 ticks > 66000
mkdir -p "$pack/data/minecraft/timeline"
for timeline in day moon villager_schedule early_game; do
	jq --tab --arg timeline "$timeline" '
		def shorter: . * 11 / 12 | round;
		if $timeline == "day" and .period_ticks != 72000 then error("matchas day isnt 72000 ticks anymore") else . end
		| (.period_ticks | values) |= shorter
		| (.time_markers[]? | if type == "object" then .ticks else . end) |= shorter
		| .tracks[].keyframes[].ticks |= shorter' \
		"$(effective matcha-flavoured "data/minecraft/timeline/$timeline.json")" > "$pack/data/minecraft/timeline/$timeline.json"
done
sleeping=data/matcha/function/mechanics/sleeping
mkdir -p "$pack/$sleeping"
while read -r function old new; do
	file=$pack/$sleeping/$function.mcfunction
	[ -f "$file" ] || tr -d '\r' < "$(effective matcha-flavoured "$sleeping/$function.mcfunction")" > "$file"
	grep -q "^[^#].*$old" "$file" || {
		echo "mc-server-pack: no $old in matchas $function anymore" >&2
		exit 1
	}
	sed "/^#/!s/$old/$new/" "$file" > "$work/sleeping"
	cp "$work/sleeping" "$file"
done << 'EOF'
calculate_sleep_duration 36000 33000
calculate_sleep_duration 69000 63250
calculate_sleep_duration 72000 66000
calculate_sleep_rate 300 275
EOF

# path + file, last pack wins, own ones after all others
all_packs() { # recipe|advancement
	{
		find "$work/packs" -mindepth 1 -maxdepth 1 ! -name vane-resourcepack | LC_ALL=C sort | while read -r unzipped; do layers "${unzipped##*/}"; done
		printf '%s\n' "$hand" "$pack"
	} | while read -r layer; do
		[ ! -d "$layer/data" ] || (cd "$layer" && find data -name '*.json') |
			sed -n "s|^data/[^/]*/$1/.*|& $layer/&|p"
	done | awk '{ file[$1] = $2 } END { for (path in file) print path, file[path] }'
}
all_packs advancement | cut -d' ' -f2 | tr '\n' '\0' |
	xargs -0 jq -r '.rewards.recipes[]?' > "$work/unlocked"
# minecraft: ones have their advancement in vanilla. debug: needs a command block. smithing, stonecutter + campfire have no book
all_packs recipe | grep -vE '^data/(minecraft|debug)/' | while read -r path file; do
	name=${path#data/}
	id=${name%%/*}:${name#*/recipe/}
	id=${id%.json}
	! grep -qxF -- "$id" "$work/unlocked" || continue
	unlock=$pack/data/server/advancement/recipe_unlocks/${name%%/*}/${name#*/recipe/}
	mkdir -p "${unlock%/*}"
	jq --tab --arg id "$id" '
		select(.type | test("^(minecraft:)?(crafting_(shaped|shapeless|transmute|dye|imbue)|smelting|blasting|smoking)$"))
		| [.key[]?, .ingredients[]?, .ingredient, .input, .material, .target, .dye, .source | values] | unique
		| if . == [] then error("\($id): no ingredients") else . end
		| {criteria: (to_entries | map({key: "ingredient_\(.key + 1)", value: {trigger: "minecraft:inventory_changed",
			conditions: {items: [{items: .value}]}}}) | from_entries),
		  requirements: [to_entries | map("ingredient_\(.key + 1)")],
		  rewards: {recipes: [$id]}}' "$file" > "$unlock"
	[ -s "$unlock" ] || rm "$unlock"
done
find "$pack/data/server/advancement/recipe_unlocks" -type d -empty -delete

own_files() { # pack
	(cd "$1" && find data -type f | sed '/^data\/[^/]*\/tags\//d' | sort)
}
own_files "$hand" > "$work/by-hand"
own_files "$pack" > "$work/generated-files"
comm -12 "$work/by-hand" "$work/generated-files" > "$work/twice"
[ ! -s "$work/twice" ] || {
	echo "mc-server-pack: made here + by hand in the server pack, 1 of them does nothing:" >&2
	cat "$work/twice" >&2
	exit 1
}
# packs after "server" win from it ∴ its version does nothing
cat "$work/by-hand" "$work/generated-files" > "$work/own"
LC_ALL=C awk 'NR == FNR { own[$1]; next } $1 > "server" && $2 in own { print $2 ": " $1 }' "$work/own" "$work/files" > "$work/late"
[ ! -s "$work/late" ] || {
	echo "mc-server-pack: these packs load after the server packs, file of those does nothing:" >&2
	cat "$work/late" >&2
	exit 1
}

jq --tab '{pack: {description: "server tweaks made from other packs", min_format: .pack.min_format, max_format: .pack.max_format}}' \
	"$work/packs/matcha-flavoured/pack.mcmeta" > "$pack/pack.mcmeta"
{
	echo "# made by guix/server/minecraft/mc-server-pack.sh from these zips (sha512 path)"
	cat "$work/made-from"
} > "$pack/made-from.txt"
rm -rf "$hand-generated"
cp -R "$pack" "$hand-generated"
cp "$work/vane-names.sed" "${manifest%/*}/vane-names.sed"
echo "format $format: $merged merged files, $(sort -u "$work/enchantments" | wc -l) enchantments in the table," \
	"$(wc -l < "$work/priced") w/ own costs"
