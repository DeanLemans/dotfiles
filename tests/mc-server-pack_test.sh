#!/bin/sh
# guix/server/mc-server-pack.sh: server pack parts made from the zips (merged loot, enchanting table,
# max_cost fixes, matcha setup w/o dev messages). zips from file:// urls, made w/ bsdtar
oneTimeSetUp() {
	repo=$SHUNIT_TMPDIR/repo
	pack=$repo/minecraft/world/datapacks/server
	tables=$pack/data/minecraft/loot_table
	matcha=$SHUNIT_TMPDIR/matcha
	lib=$SHUNIT_TMPDIR/lib
	other=$SHUNIT_TMPDIR/other
	vane=$SHUNIT_TMPDIR/vane

	file "$matcha" data/minecraft/loot_table/entities/zombie.json '{"type": "minecraft:entity", "pools": [{"rolls": 1, "entries": [{"type": "minecraft:item", "name": "minecraft:rabbit_hide"}]}]}'
	file "$matcha" data/minecraft/loot_table/entities/pig.json '{"pools": []}'
	file "$matcha" data/matcha/enchantment/low.json '{"min_cost": {"base": 1}, "max_cost": {"base": 1, "per_level_above_first": 1}}'
	file "$matcha" data/matcha/enchantment/fine.json '{"max_cost": {"base": 30}}'
	file "$matcha" data/minecraft/enchantment/sharpness.json '{"max_cost": {"base": 1}}'
	file "$matcha" data/matcha/tags/enchantment/exclusive_set/low.json '{"values": []}'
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
	file "$other" pack.mcmeta '{"pack": {"min_format": 121, "max_format": 121}}'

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
	for name in matcha lib other vane; do
		rm -f "$SHUNIT_TMPDIR/$name.zip"
		bsdtar -a -cf "$SHUNIT_TMPDIR/$name.zip" -C "$SHUNIT_TMPDIR/$name" .
	done
	{
		echo "# comment"
		echo "${matcha_hash:-$(sha512sum "$SHUNIT_TMPDIR/matcha.zip" | cut -d' ' -f1)} world/datapacks/matcha-flavoured.zip file://$SHUNIT_TMPDIR/matcha.zip"
		line lib world/datapacks/5555ff-lib.zip
		line other world/datapacks/other.zip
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
	# no minecraft:*, tags or enchantments of overlays that dont apply
	assertEquals '{"replace":true,"values":["#minecraft:non_treasure","matcha:fine","matcha:low","other:zap","vane_enchantments:take_off","vane_enchantments:wings"]}' \
		"$(jq -c . "$pack/data/minecraft/tags/enchantment/in_enchanting_table.json")"
}

testLowMaxCostFixed() {
	make_pack || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals '{"min_cost":{"base":1},"max_cost":{"base":15,"per_level_above_first":1}}' \
		"$(jq -c . "$pack/data/matcha/enchantment/low.json")"
	assertEquals "only low gets a copy" low.json "$(ls "$pack/data/matcha/enchantment")"
	assertFalse "minecraft enchantment copied" "[ -e '$pack/data/minecraft/enchantment' ]"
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
