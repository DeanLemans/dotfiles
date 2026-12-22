#!/bin/sh
# guix/server/mc-server-pack.sh: server pack parts made from the zips (merged loot, enchanting table,
# max_cost fixes, matcha setup w/o dev messages, merged mob-heads-powers files, packs replacing the same
# file). zips from file:// urls, made w/ bsdtar
oneTimeSetUp() {
	repo=$SHUNIT_TMPDIR/repo
	pack=$repo/minecraft/world/datapacks/server
	tables=$pack/data/minecraft/loot_table
	matcha=$SHUNIT_TMPDIR/matcha
	lib=$SHUNIT_TMPDIR/lib
	other=$SHUNIT_TMPDIR/other
	vane=$SHUNIT_TMPDIR/vane
	heads=$SHUNIT_TMPDIR/heads

	file "$matcha" data/minecraft/loot_table/entities/zombie.json '{"type": "minecraft:entity", "pools": [{"rolls": 1, "entries": [{"type": "minecraft:item", "name": "minecraft:rabbit_hide"}]}]}'
	file "$matcha" data/minecraft/loot_table/entities/pig.json '{"pools": []}'
	file "$matcha" data/matcha/enchantment/low.json '{"min_cost": {"base": 1}, "max_cost": {"base": 1, "per_level_above_first": 1}}'
	file "$matcha" data/matcha/enchantment/fine.json '{"max_cost": {"base": 30}}'
	file "$matcha" data/minecraft/enchantment/sharpness.json '{"max_cost": {"base": 1}}'
	file "$matcha" data/matcha/tags/enchantment/exclusive_set/low.json '{"values": []}'
	file "$matcha" data/minecraft/enchantment/frost_walker.json '{"anvil_cost": 1, "effects": {"minecraft:location_changed": [{"effect": "ice"}]}}'
	file "$matcha" data/minecraft/loot_table/gameplay/piglin_bartering.json '{"type": "minecraft:barter", "pools": [{"rolls": 1, "entries": [{"type": "minecraft:item", "name": "minecraft:gold_nugget"}]}]}'
	mkdir -p "$matcha/data/matcha/function/setup"
	printf '# load\r\nfunction matcha:start\r\ntellraw @a "now loaded"\r\n' > "$matcha/data/matcha/function/setup/load.mcfunction"
	printf 'function matcha:update\ntellraw @a "player updated"\n' > "$matcha/data/matcha/function/setup/update_this_player.mcfunction"
	matcha_mcmeta='{"pack": {"min_format": [121, 0], "max_format": [121, 0]}}'

	# overlay-107 applies on format 121 + wins over data/, overlay-129 doesnt
	vanilla='{"rolls": 1, "entries": [{"type": "minecraft:loot_table", "value": "vanilla:entities/zombie"}]}'
	file "$lib" data/minecraft/loot_table/entities/zombie.json "{\"type\": \"minecraft:entity\", \"pools\": [$vanilla, $(pool old_heads)]}"
	file "$lib" overlay-107/data/minecraft/loot_table/entities/zombie.json "{\"type\": \"minecraft:entity\", \"pools\": [$vanilla, $(pool mob_heads)]}"
	file "$lib" overlay-129/data/minecraft/loot_table/entities/zombie.json "{\"pools\": [$vanilla, $(pool future)]}"
	file "$lib" overlay-129/data/lib/enchantment/future.json '{"max_cost": {"base": 30}}'
	file "$lib" data/minecraft/loot_table/entities/cow.json "{\"pools\": [$(pool mob_heads)]}"
	file "$lib" pack.mcmeta '{"pack": {"min_format": [88, 0], "max_format": [129, 0]}, "overlays": {"entries": [
		{"directory": "overlay-107", "min_format": 107, "max_format": [129, 0]},
		{"directory": "overlay-129", "min_format": 129, "max_format": [129, 0]}]}}'

	file "$other" data/other/enchantment/zap.json '{"max_cost": {"base": 20}}'
	# fills a lib placeholder: in both, fine
	file "$lib" data/other/loot_table/drop.json '{"pools": []}'
	file "$other" data/other/loot_table/drop.json '{"pools": [{"rolls": 1, "entries": []}]}'
	file "$other" pack.mcmeta '{"pack": {"min_format": 121, "max_format": 121}}'

	file "$heads" data/minecraft/enchantment/frost_walker.json '{"anvil_cost": 4, "effects": {"minecraft:location_changed": [{"effect": "ice"},
		{"effect": "moss", "requirements": {"slots": {"armor.head": {"items": "minecraft:player_head"}}}}]}}'
	tagged='{"type": "minecraft:entity_properties", "entity": "this", "predicate": {"type": "minecraft:piglin"}}'
	file "$heads" data/minecraft/loot_table/gameplay/piglin_bartering.json "{\"pools\": [
		{\"condition\": {\"type\": \"minecraft:inverted\", \"term\": $tagged}, \"rolls\": 1, \"entries\": [{\"type\": \"minecraft:item\", \"name\": \"minecraft:obsidian\"}]},
		{\"condition\": $tagged, \"rolls\": 1, \"entries\": [{\"type\": \"minecraft:item\", \"name\": \"minecraft:music_disc_13\"}]}]}"
	file "$heads" data/mob_heads_powers/enchantment/lava_walker.json '{"max_cost": {"base": 25}}'
	file "$heads" pack.mcmeta '{"pack": {"min_format": [121, 0], "max_format": [999, 0]}}'

	file "$vane" assets/vane_enchantments/lang/en_us.json '{"vane_enchantments.EnchantmentTakeOff.Name": "Take Off",
		"vane_enchantments.EnchantmentTakeOff.Description": "boost", "vane_enchantments.EnchantmentWings.Name": "Wings"}'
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

# zips the packs, writes the manifest + runs the script, stale files from an older run in the pack
make_pack() {
	rm -rf "$repo"
	file "$tables" old/stale.json '{}'
	file "$pack" data/matcha/enchantment/stale.json '{}'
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
		# not enabled / no datapack: never fetched
		echo "$(printf x | sha512sum | cut -d' ' -f1) datapacks-available/off.zip file://$SHUNIT_TMPDIR/missing.zip"
		echo "$(printf x | sha512sum | cut -d' ' -f1) purpur-server/plugins/x.jar file://$SHUNIT_TMPDIR/missing.jar"
	} > "$repo/minecraft-files.txt"
	sh guix/server/mc-server-pack.sh "$repo/minecraft-files.txt" > "$SHUNIT_TMPDIR/out" 2>&1
}

pools_of() { # table: the item or loot table of every pool
	jq -c '[.pools[].entries[] | .name // .value]' "$tables/$1.json"
}

testMergeKeepsBoth() {
	make_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	# matchas pools, the lib ones of the overlay that applies, w/o the vanilla copy
	assertEquals '["minecraft:rabbit_hide","mob_heads:entities/zombie"]' "$(pools_of entities/zombie)"
	assertEquals minecraft:entity "$(jq -r .type "$tables/entities/zombie.json")"
	assertFalse "lib only table merged" "[ -e '$tables/entities/cow.json' ]"
	assertFalse "matcha only table merged" "[ -e '$tables/entities/pig.json' ]"
	assertFalse "stale merge stays" "[ -e '$tables/old/stale.json' ]"
	assertEquals "$(grep -E 'world/datapacks/|resourcepack/' "$repo/minecraft-files.txt" | cut -d' ' -f1,2 | sort)" \
		"$(grep -v '^#' "$pack/made-from.txt" | sort)"
}

testEnchantingTable() {
	make_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	# no minecraft:*, tags, enchantments of overlays that dont apply or lava_walker
	assertEquals '{"replace":true,"values":["#minecraft:non_treasure","matcha:fine","matcha:low","other:zap","vane_enchantments:take_off","vane_enchantments:wings"]}' \
		"$(jq -c . "$pack/data/minecraft/tags/enchantment/in_enchanting_table.json")"
}

testLowMaxCostFixed() {
	make_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals '{"min_cost":{"base":1},"max_cost":{"base":15,"per_level_above_first":1}}' \
		"$(jq -c . "$pack/data/matcha/enchantment/low.json")"
	assertEquals "only low gets a copy" low.json "$(ls "$pack/data/matcha/enchantment")"
	assertFalse "minecraft enchantment copied" "[ -e '$pack/data/minecraft/enchantment/sharpness.json' ]"
}

# matchas + the head parts
testMobHeadsPowersMerged() {
	make_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals '[1,"ice","moss"]' "$(jq -c '[.anvil_cost] + [.effects["minecraft:location_changed"][].effect]' "$pack/data/minecraft/enchantment/frost_walker.json")"
	assertEquals '["minecraft:barter","minecraft:inverted:minecraft:gold_nugget","minecraft:entity_properties:minecraft:music_disc_13"]' \
		"$(jq -c '[.type] + [.pools[] | .condition.type + ":" + .entries[0].name]' "$tables/gameplay/piglin_bartering.json")"
}

testSameFileFails() {
	file "$other" data/minecraft/loot_table/entities/pig.json '{"pools": []}'
	assertFalse "made w/ 2 packs replacing pig" make_pack
	assertContains "$(cat "$SHUNIT_TMPDIR/out")" "data/minecraft/loot_table/entities/pig.json: matcha-flavoured other"
	rm "$other/data/minecraft/loot_table/entities/pig.json"
}

testSetupWithoutTellraw() {
	make_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals "$(printf '# load\nfunction matcha:start')" "$(cat "$pack/data/matcha/function/setup/load.mcfunction")"
	assertEquals "function matcha:update" "$(cat "$pack/data/matcha/function/setup/update_this_player.mcfunction")"
}

# matcha says the format: on 129 the lib overlay-129 applies
testFormatFromMatcha() {
	matcha_mcmeta='{"pack": {"min_format": [129, 0], "max_format": [129, 0]}}'
	make_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals '["minecraft:rabbit_hide","future:entities/zombie"]' "$(pools_of entities/zombie)"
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
