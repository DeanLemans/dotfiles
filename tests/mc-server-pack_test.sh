#!/bin/sh
# checks: guix/server/minecraft/mc-server-pack.sh
# zips from file:// urls, made w/ bsdtar
oneTimeSetUp() {
	repo=$SHUNIT_TMPDIR/repo
	hand=$repo/files/world/datapacks/server
	pack=$repo/files/world/datapacks/server-generated
	tables=$pack/data/minecraft/loot_table
	matcha=$SHUNIT_TMPDIR/matcha
	lib=$SHUNIT_TMPDIR/lib
	other=$SHUNIT_TMPDIR/other
	vane=$SHUNIT_TMPDIR/vane
	heads=$SHUNIT_TMPDIR/heads

	file "$matcha" data/minecraft/loot_table/entities/zombie.json '{"type": "minecraft:entity", "pools": [{"rolls": 1, "entries": [{"type": "minecraft:item", "name": "minecraft:rabbit_hide"}],
		"condition": {"type": "minecraft:all_of", "terms": [{"type": "minecraft:inverted", "term": "NoDrops"}]}}]}'
	file "$matcha" data/minecraft/loot_table/entities/blaze.json '{"pools": [{"rolls": 1, "entries": [{"type": "minecraft:item", "name": "minecraft:blaze_powder"}]}]}'
	file "$matcha" data/matcha/recipe/crafting/stabilised_estus.json '{"type": "minecraft:crafting_shapeless", "ingredients": ["minecraft:x"],
		"result": {"id": "minecraft:blaze_rod", "components": {"minecraft:item_name": "Stabilised Estus"}}}'
	file "$matcha" data/minecraft/timeline/day.json '{"period_ticks": 72000, "time_markers": {"minecraft:day": 3000, "minecraft:noon": {"ticks": 18000}},
		"tracks": {"sky": {"keyframes": [{"ticks": 36000, "value": 1}]}}}'
	for timeline in moon villager_schedule early_game; do
		file "$matcha" "data/minecraft/timeline/$timeline.json" '{"tracks": {"x": {"keyframes": [{"ticks": 72000, "value": 1}]}}}'
	done
	sleeping=data/matcha/function/mechanics/sleeping
	file "$matcha" "$sleeping/calculate_sleep_duration.mcfunction" "$(printf '# 72000 = day\nadd 36000\nadd 69000\nadd 72000')"
	file "$matcha" "$sleeping/calculate_sleep_rate.mcfunction" 'set rate 300'
	for path in recipe/food/campfire/dried_kelp recipe/food/crafting/dried_kelp_from_dried_kelp_block loot_table/food/minecraft/dried_kelp; do
		file "$matcha" "data/matcha/$path.json" "$(cooked water_breathing 200 0:10)"
	done
	file "$matcha" data/matcha/recipe/food/campfire/braised_crimson_fungus.json "$(cooked weakness 600 0:30)"
	file "$matcha" data/matcha/recipe/food/campfire/golden_steamed_carrots.json "$(cooked night_vision 1200 1:00)"
	file "$matcha" data/minecraft/loot_table/entities/pig.json '{"pools": []}'
	file "$matcha" data/matcha/enchantment/low.json '{"min_cost": {"base": 1}, "max_cost": {"base": 1, "per_level_above_first": 1}}'
	file "$matcha" data/matcha/enchantment/fine.json '{"min_cost": {"base": 5}, "max_cost": {"base": 30}}'
	file "$matcha" data/matcha/enchantment/angry.json '{"min_cost": {"base": 5}, "max_cost": {"base": 30}}'
	file "$matcha" data/matcha/enchantment/big.json '{"description": {"translate": "big"}, "min_cost": {"base": 0}, "max_cost": {"base": 0}}'
	file "$matcha" data/minecraft/enchantment/sharpness.json '{"max_cost": {"base": 1}}'
	file "$matcha" data/matcha/tags/enchantment/exclusive_set/low.json '{"values": []}'
	file "$matcha" data/minecraft/enchantment/frost_walker.json '{"anvil_cost": 1, "effects": {"minecraft:location_changed": [{"effect": "ice"}]}}'
	file "$matcha" data/minecraft/loot_table/gameplay/piglin_bartering.json '{"type": "minecraft:barter", "pools": [{"rolls": 1, "entries": [{"type": "minecraft:item", "name": "minecraft:gold_nugget"}]}]}'
	file "$matcha" data/minecraft/dimension_type/overworld.json '{"min_y": -64, "height": 384, "logical_height": 384, "has_ceiling": false}'
	file "$matcha" data/minecraft/dimension_type/the_nether.json '{"min_y": 0, "height": 256, "logical_height": 128, "has_ceiling": true}'
	mkdir -p "$matcha/data/matcha/function/setup"
	printf '# load\r\nfunction matcha:start\r\ntellraw @a "now loaded"\r\n' > "$matcha/data/matcha/function/setup/load.mcfunction"
	printf 'function matcha:update\ntellraw @a "player updated"\n' > "$matcha/data/matcha/function/setup/update_this_player.mcfunction"
	file "$matcha" data/matcha/function/setup/scoreboard/player_setup.mcfunction 'execute store result score @s Hearts run attribute @s minecraft:max_health get'
	for recipe in kiln/charcoal kiln/glass_from_smoking_sand kiln/glass_from_smoking_quartz kiln/brick_from_smoking_clay_ball \
		blast/silver_from_blasting_raw_silver blast/iron_block_from_blasting_raw_iron_block \
		blast/gold_block_from_blasting_raw_gold_block blast/copper_block_from_blasting_raw_copper_block; do
		file "$matcha" "data/matcha/recipe/$recipe.json" '{"type": "minecraft:smoking", "cookingtime": 200, "ingredient": "minecraft:x", "result": {"id": "minecraft:y"}}'
	done
	for metal in iron gold copper; do
		file "$matcha" "data/matcha/recipe/blast/${metal}_ingot_from_blasting_${metal}_materials.json" \
			"{\"type\": \"minecraft:blasting\", \"cookingtime\": 200, \"ingredient\": [\"minecraft:${metal}_sword\", \"minecraft:raw_$metal\"], \"result\": {\"id\": \"minecraft:${metal}_ingot\"}}"
	done
	silk='{"type": "minecraft:item", "name": "minecraft:ore", "condition": {"enchantments": "minecraft:silk_touch"}}'
	for drop in gold_ingot stone; do
		file "$matcha" "data/minecraft/loot_table/blocks/$drop.json" "{\"pools\": [{\"rolls\": 1, \"entries\": [{\"type\": \"minecraft:alternatives\", \"children\": [
			$silk, {\"type\": \"minecraft:item\", \"name\": \"minecraft:$drop\", \"condition\": {\"enchantments\": \"matcha:adamant_tool\"}},
			{\"type\": \"minecraft:item\", \"name\": \"minecraft:raw\"}]}]}]}"
	done
	cp "$matcha/data/minecraft/loot_table/blocks/gold_ingot.json" "$matcha/data/minecraft/loot_table/blocks/nether_gold_ore.json"
	for ore in redstone_ore deepslate_redstone_ore; do
		file "$matcha" "data/minecraft/loot_table/blocks/$ore.json" "{\"pools\": [{\"rolls\": 1, \"entries\": [{\"type\": \"minecraft:alternatives\", \"children\": [
			$silk, {\"type\": \"minecraft:item\", \"name\": \"minecraft:bone\"}]}]}]}"
	done
	file "$matcha" data/minecraft/loot_table/entities/witch.json '{"pools": [
		{"rolls": 3, "entries": [{"type": "minecraft:item", "name": "minecraft:spider_eye"}]},
		{"rolls": 1, "entries": [{"type": "minecraft:item", "name": "minecraft:glowstone_dust"}], "condition": {"type": "minecraft:killed_by_player"}}]}'
	for number in $(seq 20); do
		file "$matcha" "data/matcha/recipe/food/meal$number.json" "$(food "meal$number" 72)"
	done
	file "$matcha" data/matcha/recipe/food/snack.json "$(food snack 60)"
	file "$matcha" data/matcha/recipe/cut.json '{"type": "minecraft:stonecutting", "ingredient": "minecraft:x"}'
	file "$matcha" data/matcha/advancement/recipe_unlocks/x.json '{"rewards": {"recipes": ["matcha:food/snack", "matcha:misspelled"]}}'
	matcha_mcmeta='{"pack": {"min_format": [121, 0], "max_format": [121, 0]}}'

	# overlay-107 applies on format 121 + wins over data/, overlay-129 doesnt
	vanilla='{"rolls": 1, "entries": [{"type": "minecraft:loot_table", "value": "vanilla:entities/zombie"}]}'
	file "$lib" data/minecraft/loot_table/entities/zombie.json "{\"type\": \"minecraft:entity\", \"pools\": [$vanilla, $(pool old_heads)]}"
	file "$lib" overlay-107/data/minecraft/loot_table/entities/zombie.json "{\"type\": \"minecraft:entity\", \"pools\": [$vanilla, $(pool mob_heads)]}"
	file "$lib" overlay-129/data/minecraft/loot_table/entities/zombie.json "{\"pools\": [$vanilla, $(pool future)]}"
	file "$lib" overlay-129/data/lib/enchantment/future.json '{"max_cost": {"base": 30}}'
	file "$lib" data/minecraft/loot_table/entities/witch.json '{"pools": [
		{"rolls": 1, "entries": [{"type": "minecraft:loot_table", "value": "vanilla:entities/witch"}]},
		{"rolls": 1, "entries": [{"type": "minecraft:loot_table", "value": "mob_heads:entities/witch"}]}]}'
	file "$lib" data/minecraft/loot_table/entities/blaze.json '{"pools": [
		{"rolls": 1, "entries": [{"type": "minecraft:loot_table", "value": "vanilla:entities/blaze"}]},
		{"rolls": 1, "entries": [{"type": "minecraft:loot_table", "value": "mob_heads:entities/blaze"}]}]}'
	file "$lib" data/minecraft/loot_table/entities/cow.json "{\"pools\": [$(pool mob_heads)]}"
	file "$lib" pack.mcmeta '{"pack": {"min_format": [88, 0], "max_format": [129, 0]}, "overlays": {"entries": [
		{"directory": "overlay-107", "min_format": 107, "max_format": [129, 0]},
		{"directory": "overlay-129", "min_format": 129, "max_format": [129, 0]}]}}'

	file "$other" data/other/enchantment/zap.json '{"min_cost": {"base": 5}, "max_cost": {"base": 20}}'
	# fills lib placeholder: in both is fine
	file "$lib" data/other/loot_table/drop.json '{"pools": []}'
	file "$other" data/other/loot_table/drop.json '{"pools": [{"rolls": 1, "entries": []}]}'
	file "$other" pack.mcmeta '{"pack": {"min_format": 121, "max_format": 121}}'

	file "$heads" data/minecraft/enchantment/frost_walker.json '{"anvil_cost": 4, "effects": {"minecraft:location_changed": [{"effect": "ice"},
		{"effect": "moss", "requirements": {"slots": {"armor.head": {"items": "minecraft:player_head"}}}}]}}'
	tagged='{"type": "minecraft:entity_properties", "entity": "this", "predicate": {"type": "minecraft:piglin"}}'
	file "$heads" data/minecraft/loot_table/gameplay/piglin_bartering.json "{\"pools\": [
		{\"condition\": {\"type\": \"minecraft:inverted\", \"term\": $tagged}, \"rolls\": 1, \"entries\": [{\"type\": \"minecraft:item\", \"name\": \"minecraft:obsidian\"}]},
		{\"condition\": $tagged, \"rolls\": 1, \"entries\": [{\"type\": \"minecraft:item\", \"name\": \"minecraft:music_disc_13\"}]}]}"
	file "$heads" data/mob_heads_powers/function/unequip.mcfunction 'attribute @s max_health base set 20'
	file "$heads" data/mob_heads_powers/function/equip.mcfunction 'attribute @s max_health base set 40'
	file "$heads" data/mob_heads_powers/function/app/equip/turtle.mcfunction "$(printf 'effect give @s resistance infinite 3 true\neffect give @s slowness infinite 2 true')"
	file "$heads" data/mob_heads_powers/function/app/equip/frog.mcfunction 'effect give @s regeneration infinite 1 true'
	file "$heads" data/mob_heads_powers/function/app/equip/squid.mcfunction 'effect give @s night_vision infinite 0 true'
	file "$heads" data/mob_heads_powers/enchantment/lava_walker.json '{"max_cost": {"base": 25}}'
	file "$heads" pack.mcmeta '{"pack": {"min_format": [121, 0], "max_format": [999, 0]}}'

	file "$vane" assets/vane_enchantments/lang/en_us.json '{"vane_enchantments.EnchantmentTakeOff.Name": "Take Off",
		"vane_enchantments.EnchantmentTakeOff.Description": "boost", "vane_enchantments.EnchantmentWings.Name": "Wings"}'
}

food() { # name regeneration ticks
	echo "{\"type\": \"minecraft:crafting_shapeless\", \"ingredients\": [\"minecraft:x\", [\"minecraft:y\", \"minecraft:z\"]], \"result\": {\"components\": {\"minecraft:item_model\": \"matcha:$1\", \"minecraft:consumable\": {\"on_consume_effects\": [{\"effects\": [
		{\"id\": \"minecraft:regeneration\", \"amplifier\": 2, \"duration\": $2, \"show_icon\": false}]}]}}}}"
}

cooked() { # effect ticks time
	echo "{\"type\": \"minecraft:campfire_cooking\", \"ingredient\": \"minecraft:x\", \"result\": {\"id\": \"minecraft:x\", \"components\": {
		\"minecraft:lore\": [{\"translate\": \"x\", \"with\": [\"$3\"]}], \"minecraft:consumable\": {\"on_consume_effects\": [
			{\"type\": \"minecraft:apply_effects\", \"effects\": [
				{\"id\": \"minecraft:regeneration\", \"amplifier\": 2, \"duration\": 24, \"show_icon\": false},
				{\"id\": \"minecraft:$1\", \"duration\": $2, \"show_icon\": true}]},
			{\"type\": \"minecraft:remove_effects\", \"effects\": \"#matcha:harmful\"}]}}}}"
}

pool() { # namespace: a lib pool w/ its loot table
	echo "{\"rolls\": 1, \"entries\": [{\"type\": \"minecraft:loot_table\", \"value\": \"$1:entities/zombie\"}]}"
}

file() { # folder path content
	mkdir -p "$(dirname "$1/$2")"
	printf '%s\n' "$3" > "$1/$2"
}

line() { # name path: manifest line of its zip
	echo "$(sha512sum "$SHUNIT_TMPDIR/$1.zip" | cut -d' ' -f1) $2 file://$SHUNIT_TMPDIR/$1.zip"
}

# for tests that only read it ∵ making takes a second
shared_pack() {
	[ -e "$SHUNIT_TMPDIR/shared" ] || { make_pack && touch "$SHUNIT_TMPDIR/shared"; }
}

# generated pack has a stale file from older run
make_pack() {
	rm -f "$SHUNIT_TMPDIR/shared"
	rm -rf "$repo"
	file "$tables" old/stale.json '{}'
	file "$hand" data/server/recipe/vanilla/bread.json '{"type": "minecraft:crafting_shaped", "key": {"W": "minecraft:wheat", "#": "#x:tag"}}'
	file "$hand" data/server/advancement/by_hand.json '{"rewards": {"recipes": ["matcha:food/meal2"]}}'
	file "$hand" data/server/tags/enchantment/overpowered.json "{\"values\": [\"matcha:big\", \"${overpowered:-vane_enchantments:wings}\"]}"
	file "$hand" data/server/tags/enchantment/strong.json '{"values": ["matcha:angry"]}'
	printf '%s\n' "$matcha_mcmeta" > "$matcha/pack.mcmeta"
	for name in matcha lib other heads vane; do
		rm -f "$SHUNIT_TMPDIR/$name.zip"
		bsdtar -a -cf "$SHUNIT_TMPDIR/$name.zip" -C "$SHUNIT_TMPDIR/$name" .
	done
	{
		echo "# comment"
		echo "${matcha_hash:-$(sha512sum "$SHUNIT_TMPDIR/matcha.zip" | cut -d' ' -f1)} world/datapacks/matcha-flavoured.zip file://$SHUNIT_TMPDIR/matcha.zip"
		line lib world/datapacks/5555ff-lib.zip
		line other world/datapacks/other.zip
		line heads world/datapacks/mob-heads-powers.zip
		line vane resourcepack/vane.zip
		# not enabled/no datapack: never fetched
		echo "$(printf x | sha512sum | cut -d' ' -f1) datapacks-available/off.zip file://$SHUNIT_TMPDIR/missing.zip"
		echo "$(printf x | sha512sum | cut -d' ' -f1) purpur-server/plugins/x.jar file://$SHUNIT_TMPDIR/missing.jar"
	} > "$repo/minecraft-files.txt"
	sh guix/server/minecraft/mc-server-pack.sh "$repo/minecraft-files.txt" > "$SHUNIT_TMPDIR/out" 2>&1
}

pools_of() { # table: the item or loot table of every pool
	jq -c '[.pools[].entries[] | .name // .value]' "$tables/$1.json"
}

testMergeKeepsBoth() {
	shared_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	# matchas pools + lib ones of overlay that applies, w/o vanilla copy
	assertEquals '["minecraft:rabbit_hide","mob_heads:entities/zombie","minecraft:rotten_flesh","minecraft:iron_ingot"]' "$(pools_of entities/zombie)"
	assertEquals minecraft:entity "$(jq -r .type "$tables/entities/zombie.json")"
	assertFalse "lib only table merged" "[ -e '$tables/entities/cow.json' ]"
	assertFalse "matcha only table merged" "[ -e '$tables/entities/pig.json' ]"
	assertFalse "stale merge stays" "[ -e '$tables/old/stale.json' ]"
	assertEquals "$(grep -E 'world/datapacks/|resourcepack/' "$repo/minecraft-files.txt" | cut -d' ' -f1,2 | sort)" \
		"$(grep -v '^#' "$pack/made-from.txt" | sort)"
}

testEnchantingTable() {
	shared_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	# no minecraft:*, tags, lava_walker/enchantments of overlays that dont apply
	assertEquals '{"replace":true,"values":["#minecraft:non_treasure","matcha:angry","matcha:big","matcha:fine","matcha:low","other:zap","vane_enchantments:take_off","vane_enchantments:wings"]}' \
		"$(jq -c . "$pack/data/minecraft/tags/enchantment/in_enchanting_table.json")"
}

testBlastFurnaceAndKiln() {
	shared_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	recipes=$pack/data/matcha/recipe
	assertEquals "2, 2x as fast" '[2,100]' "$(jq -c '[.result.count, .cookingtime]' "$recipes/kiln/charcoal.json")"
	assertEquals 100 "$(jq .cookingtime "$pack/data/server/recipe/blast/raw_gold.json")"
	assertEquals '["minecraft:raw_gold",2]' "$(jq -c '[.ingredient, .result.count]' "$pack/data/server/recipe/blast/raw_gold.json")"
	assertEquals "gear stays 1" '[["minecraft:gold_sword"],null]' \
		"$(jq -c '[.ingredient, .result.count]' "$recipes/blast/gold_ingot_from_blasting_gold_materials.json")"
	assertEquals "adamant drops it again, silk touch doesnt" \
		'[["minecraft:ore","minecraft:gold_ingot","minecraft:raw"],[null,"minecraft:gold_ingot"]]' \
		"$(jq -c '[.pools[].entries[0].children | map(.name)]' "$tables/blocks/gold_ingot.json")"
	assertFalse "stone doubled" "[ -e '$tables/blocks/stone.json' ]"
	assertFalse "nether gold doubled" "[ -e '$tables/blocks/nether_gold_ore.json' ]"
}

testRedstoneDrops() {
	shared_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	for ore in redstone_ore deepslate_redstone_ore; do
		assertEquals "$ore, silk touch only gives the ore" \
			'[["minecraft:ore","minecraft:bone"],[null,"minecraft:redstone"]]' \
			"$(jq -c '[.pools[].entries[0].children | map(.name)]' "$tables/blocks/$ore.json")"
	done
	assertEquals '["minecraft:spider_eye","minecraft:glowstone_dust","mob_heads:entities/witch","minecraft:redstone"]' "$(pools_of entities/witch)"
	assertEquals "only when a player kills it" '{"type":"minecraft:killed_by_player"}' "$(jq -c '.pools[-1].condition' "$tables/entities/witch.json")"
}

testFurnaceLikeVanilla() {
	shared_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	furnace=$pack/data/server/recipe/furnace
	assertEquals '[["minecraft:raw_iron","minecraft:iron_ore","minecraft:deepslate_iron_ore"],{"id":"minecraft:iron_ingot"},200]' \
		"$(jq -c '[.ingredient, .result, .cookingtime]' "$furnace/iron_ingot.json")"
	assertEquals '["minecraft:iron_sword"]' "$(jq -c .ingredient "$furnace/iron_nugget.json")"
	assertEquals 16 "$(find "$furnace" -name '*_glazed_terracotta.json' | wc -l)"
}

testRecipeUnlocks() {
	shared_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	unlocks=$pack/data/server/advancement/recipe_unlocks
	assertEquals '[["minecraft:x",["minecraft:y","minecraft:z"]],[["ingredient_1","ingredient_2"]],["matcha:food/meal1"]]' \
		"$(jq -c '[[.criteria[].conditions.items[].items], .requirements, .rewards.recipes]' "$unlocks/matcha/food/meal1.json")"
	assertEquals '["#x:tag","minecraft:wheat"]' "$(jq -c '[.criteria[].conditions.items[].items]' "$unlocks/server/vanilla/bread.json")"
	assertTrue "made recipe without unlock" "[ -e '$unlocks/server/furnace/iron_ingot.json' ]"
	assertFalse "matcha unlocks it already" "[ -e '$unlocks/matcha/food/snack.json' ]"
	assertFalse "stonecutter has no book" "[ -e '$unlocks/matcha/cut.json' ]"
	assertFalse "server pack unlocks it already" "[ -e '$unlocks/matcha/food/meal2.json' ]"
}

# next to matchas drops
testMobDrops() {
	shared_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals "not from mobs that drop nothing" '["NoDrops","NoDrops"]' \
		"$(jq -c '[.pools[-2:][].condition | [.. | .term? | strings][0]]' "$tables/entities/zombie.json")"
	assertEquals '["minecraft:blaze_powder","mob_heads:entities/blaze","minecraft:blaze_rod"]' "$(pools_of entities/blaze)"
	assertEquals "stacks w/ crafted ones" '{"minecraft:item_name":"Stabilised Estus"}' \
		"$(jq -c '.pools[-1].entries[0].modifier.functions[-1].components' "$tables/entities/blaze.json")"
}

# 11/12 of matchas
testShorterDays() {
	shared_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals '[66000,2750,16500,33000]' "$(jq -c '[.period_ticks, .time_markers["minecraft:day"], .time_markers["minecraft:noon"].ticks,
		.tracks.sky.keyframes[0].ticks]' "$pack/data/minecraft/timeline/day.json")"
	assertEquals 66000 "$(jq '.tracks.x.keyframes[0].ticks' "$pack/data/minecraft/timeline/moon.json")"
	assertEquals "$(printf '# 72000 = day\nadd 33000\nadd 63250\nadd 66000')" "$(cat "$pack/$sleeping/calculate_sleep_duration.mcfunction")"
	assertEquals 'set rate 275' "$(cat "$pack/$sleeping/calculate_sleep_rate.mcfunction")"
}

testMadeAndByHandFails() {
	make_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	file "$hand" data/minecraft/timeline/day.json '{}'
	touch "$pack/old"
	assertContains "$(sh guix/server/minecraft/mc-server-pack.sh "$repo/minecraft-files.txt" 2>&1)" "data/minecraft/timeline/day.json"
	assertTrue "old pack gone when it fails" "[ -e '$pack/old' ]"
}

testCookedFoodLastsLonger() {
	shared_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	for path in recipe/food/campfire/dried_kelp recipe/food/crafting/dried_kelp_from_dried_kelp_block loot_table/food/minecraft/dried_kelp; do
		assertEquals "$path" '[[24,600],"0:30"]' "$(jq -c '.result.components | [[."minecraft:consumable".on_consume_effects[0].effects[].duration],
			."minecraft:lore"[0].with[0]]' "$pack/data/matcha/$path.json")"
	done
	for same in braised_crimson_fungus golden_steamed_carrots; do
		assertFalse "$same changed" "[ -e '$pack/data/matcha/recipe/food/campfire/$same.json' ]"
	done
}

testMeals() {
	shared_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	advancements=$pack/data/server/advancement
	assertEquals 20 "$(find "$advancements/new_meal" -name '*.json' | wc -l)"
	assertFalse "snack is a meal" "[ -e '$advancements/new_meal/snack.json' ]"
	assertEquals '[20,20]' "$(jq -c '[(.criteria | length), (.requirements[0] | length)]' "$advancements/meal_eaten.json")"
	assertEquals "every meal needed" '[20,20,1]' \
		"$(jq -c '[(.criteria | length), (.requirements | length), (.requirements[0] | length)]' "$advancements/different_meals/all.json")"
}

costs_of() { # enchantment: min max weight anvil
	jq -c '[.min_cost.base, .min_cost.per_level_above_first, .max_cost.base, .weight, .anvil_cost]' "$pack/data/matcha/enchantment/$1.json"
}

testTableCosts() {
	shared_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals overpowered '[30,5,70,1,8]' "$(costs_of big)"
	assertEquals strong '[20,5,70,1,4]' "$(costs_of angry)"
	assertEquals "no costs of its own" '[10,5,70,2,2]' "$(costs_of low)"
	assertEquals '{"text":"","extra":[{"translate":"big"},{"text":" [overpowered]","color":"red"}]}' \
		"$(jq -c .description "$pack/data/matcha/enchantment/big.json")"
	assertEquals null "$(jq -c .description "$pack/data/matcha/enchantment/low.json")"
	assertEquals '{"vane_enchantments.EnchantmentWings.Name": "Wings \u00a7c[overpowered]"}' \
		"$(echo '{"vane_enchantments.EnchantmentWings.Name": "Wings"}' | sed -f "$repo/vane-names.sed")"
	assertEquals "the rest gets no copy" "angry.json big.json low.json" "$(cd "$pack/data/matcha/enchantment" && echo *)"
	assertFalse "minecraft enchantment copied" "[ -e '$pack/data/minecraft/enchantment/sharpness.json' ]"
}

testOverpoweredWorn() {
	shared_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals "$(printf 'function server:overpowered_worn/count {enchantment:"%s"}\n' matcha:big vane_enchantments:wings &&
		echo 'execute if items entity @s armor.* *[minecraft:enchantments~[{enchantments:"matcha:angry"}]] run scoreboard players add @s overpowered_worn 1')" \
		"$(cat "$pack/data/server/function/overpowered_worn/count_all.mcfunction")"
	assertContains "$(cat "$pack/data/matcha/function/setup/scoreboard/player_setup.mcfunction")" "execute unless score @s Hearts matches 1.. store result score @s Hearts run"
}

testLaterPackWinsFails() {
	mkdir -p "$SHUNIT_TMPDIR/late"
	file "$SHUNIT_TMPDIR/late" data/late/recipe/x.json '{"type": "minecraft:stonecutting"}'
	cp "$other/pack.mcmeta" "$SHUNIT_TMPDIR/late"
	bsdtar -a -cf "$SHUNIT_TMPDIR/late.zip" -C "$SHUNIT_TMPDIR/late" .
	make_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	line late world/datapacks/zz-late.zip >> "$repo/minecraft-files.txt"
	assertTrue "nothing of it overridden" "sh guix/server/minecraft/mc-server-pack.sh '$repo/minecraft-files.txt'"
	file "$hand" data/late/recipe/x.json '{"type": "minecraft:stonecutting"}'
	assertContains "$(sh guix/server/minecraft/mc-server-pack.sh "$repo/minecraft-files.txt" 2>&1)" "data/late/recipe/x.json: zz-late"
}

testUnknownTaggedFails() {
	overpowered=matcha:gone
	assertFalse "made w/ a tag of a missing enchantment" make_pack
	assertContains "$(cat "$SHUNIT_TMPDIR/out")" "matcha:gone"
	unset overpowered
}

testMobHeadsPowersMerged() {
	shared_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals '[1,"ice","moss"]' "$(jq -c '[.anvil_cost] + [.effects["minecraft:location_changed"][].effect]' "$pack/data/minecraft/enchantment/frost_walker.json")"
	assertEquals '["minecraft:barter","minecraft:inverted:minecraft:gold_nugget","minecraft:entity_properties:minecraft:music_disc_13"]' \
		"$(jq -c '[.type] + [.pools[] | .condition.type + ":" + .entries[0].name]' "$tables/gameplay/piglin_bartering.json")"
}

testBuildHeight() {
	shared_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	heights='[.height, .logical_height]'
	assertEquals '[432,432]' "$(jq -c "$heights" "$pack/data/minecraft/dimension_type/overworld.json")"
	assertEquals "nether roof stays" '[304,128]' "$(jq -c "$heights" "$pack/data/minecraft/dimension_type/the_nether.json")"
}

testHeadOffKeepsHearts() {
	shared_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals "execute if score @s Hearts matches 1.. run function matcha:mechanics/heart_container/set_max_hp" "$(cat "$pack/data/mob_heads_powers/function/unequip.mcfunction")"
	assertFalse "equip copied" "[ -e '$pack/data/mob_heads_powers/function/equip.mcfunction' ]"
}

testStrongHeadsWeaker() {
	shared_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	equip=$pack/data/mob_heads_powers/function/app/equip
	assertEquals "$(printf 'effect give @s resistance infinite 1 true\neffect give @s slowness infinite 2 true')" "$(cat "$equip/turtle.mcfunction")"
	assertEquals 'effect give @s regeneration infinite 0 true' "$(cat "$equip/frog.mcfunction")"
	assertFalse "rest copied" "[ -e '$equip/squid.mcfunction' ]"
}

testSameFileFails() {
	file "$other" data/minecraft/loot_table/entities/pig.json '{"pools": []}'
	assertFalse "made w/ 2 packs replacing pig" make_pack
	assertContains "$(cat "$SHUNIT_TMPDIR/out")" "data/minecraft/loot_table/entities/pig.json: matcha-flavoured other"
	rm "$other/data/minecraft/loot_table/entities/pig.json"
}

testSetupWithoutTellraw() {
	shared_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals "$(printf '# load\nfunction matcha:start')" "$(cat "$pack/data/matcha/function/setup/load.mcfunction")"
	assertEquals "function matcha:update" "$(cat "$pack/data/matcha/function/setup/update_this_player.mcfunction")"
}

# matcha says format: on 129 lib overlay-129 applies
testFormatFromMatcha() {
	matcha_mcmeta='{"pack": {"min_format": [129, 0], "max_format": [129, 0]}}'
	make_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals '["minecraft:rabbit_hide","future:entities/zombie","minecraft:rotten_flesh","minecraft:iron_ingot"]' "$(pools_of entities/zombie)"
	matcha_mcmeta='{"pack": {"min_format": [107, 0], "max_format": [121, 0]}}'
	assertFalse "made w/ a format range" make_pack
	assertContains "$(cat "$SHUNIT_TMPDIR/out")" "one data pack format"
	matcha_mcmeta='{"pack": {"min_format": [121, 0], "max_format": [121, 0]}}'
}

testUnexpectedLibTableFails() {
	file "$lib" overlay-107/data/minecraft/loot_table/entities/zombie.json "{\"pools\": [$(pool mob_heads)]}"
	assertFalse "merged a lib table w/o vanilla pool" make_pack
	assertContains "$(cat "$SHUNIT_TMPDIR/out")" "not one vanilla pool"
	file "$lib" overlay-107/data/minecraft/loot_table/entities/zombie.json "{\"pools\": [$vanilla, $(pool mob_heads)]}"
}

testWrongHashFails() {
	matcha_hash=$(printf x | sha512sum | cut -d' ' -f1)
	assertFalse "made from a zip w/ the wrong hash" make_pack
	assertContains "$(cat "$SHUNIT_TMPDIR/out")" "isnt the sha512"
	unset matcha_hash
}

. shunit2
