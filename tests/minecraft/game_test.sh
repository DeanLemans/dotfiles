#!/bin/sh
# `guix/check.sh minecraft`: datapacks in real game code, java parts w/ pinned jars. starts no server
server=guix/server/minecraft
manifest=$server/minecraft-files.txt
cache=${XDG_CACHE_HOME:-$HOME/.cache}/minecraft-tests

download() { # sum hash url file
	echo "$2  $4" | "$1" -c --status 2> /dev/null && return
	mkdir -p "${4%/*}"
	curl -fsSL -A mc-files -o "$4" "$3" && echo "$2  $4" | "$1" -c --status || {
		echo "game_test: cant get $3" >&2
		return 1
	}
}

oneTimeSetUp() {
	for tool in java javac bsdtar curl; do
		command -v "$tool" > /dev/null || {
			echo "game_test: no $tool installed" >&2
			return 1
		}
	done
	patched=$(grep -oE '"(purpur-server/plugins|velocity/plugins|world/datapacks)/[^"]*\.(jar|zip)"' "$server/minecraft.scm" |
		tr -d '"' | grep -vE '/(pack-fallback|sort|repair|totem|admin)\.jar$')
	packs=$SHUNIT_TMPDIR/packs
	mkdir "$packs"
	grep -v '^#' "$manifest" > "$SHUNIT_TMPDIR/lines"
	while read -r hash path url; do
		case $path in
			world/datapacks/*) ;;
			purpur-server/purpur.jar | velocity/velocity.jar) ;;
			*) printf '%s\n' "$patched" | grep -qxF -- "$path" || continue ;;
		esac
		download sha512sum "$hash" "$url" "$cache/$path" || return 1
		case $path in world/datapacks/*) cp "$cache/$path" "$packs" ;; esac
	done < "$SHUNIT_TMPDIR/lines"

	# purpur.jar says which vanilla server it patches
	bsdtar -xOf "$cache/purpur-server/purpur.jar" META-INF/download-context > "$SHUNIT_TMPDIR/vanilla" || return 1
	read -r hash url _ < "$SHUNIT_TMPDIR/vanilla" || [ -n "$hash" ] || return 1
	download sha256sum "$hash" "$url" "$cache/vanilla.jar" || return 1
	mkdir "$SHUNIT_TMPDIR/game"
	bsdtar -xf "$cache/vanilla.jar" -C "$SHUNIT_TMPDIR/game" || return 1
	classpath=$(find "$SHUNIT_TMPDIR/game" -name '*.jar' | tr '\n' ':')
}

testDatapacksLoad() {
	own=$server/files/world/datapacks/server
	cp -r "$own" "$packs"
	for pack in $(printf '%s\n' "$patched" | grep '^world/datapacks/'); do
		java "$server/patch-jar.java" "$cache/$pack" "$packs/${pack##*/}" || fail "patch-jar.java doesnt fit $pack"
	done
	assertEquals "collection checks every tick" 0 "$(bsdtar -xOf "$packs/mob-heads.zip" '*data/mob_heads/advancement/collection/*' | grep -c '"minecraft:tick"')"
	# vane adds its enchantments in code ∴ stand-ins, else tags w/ them dont load
	vane=$packs/vane/data/vane_enchantments/enchantment
	mkdir -p "$vane"
	cp "$own/pack.mcmeta" "$packs/vane"
	bsdtar -xOf "$(find "$SHUNIT_TMPDIR/game" -name 'server-*.jar')" data/minecraft/enchantment/unbreaking.json > "$SHUNIT_TMPDIR/enchantment.json"
	jq -r '.values[] | select(startswith("vane_enchantments:")) | sub(".*:"; "")' \
		"$own/data/minecraft/tags/enchantment/in_enchanting_table.json" |
		while IFS= read -r name; do cp "$SHUNIT_TMPDIR/enchantment.json" "$vane/$name.json"; done

	loader=$PWD/tests/minecraft/LoadDatapacks.java
	# game writes logs/ where it runs
	(cd "$SHUNIT_TMPDIR" && java -cp "$classpath" "$loader" "$packs") > "$SHUNIT_TMPDIR/log" 2>&1 ||
		fail "game cant load the datapacks"
	assertContains "$(tail -n 1 "$SHUNIT_TMPDIR/log")" "loaded $(($(find "$packs" -mindepth 1 -maxdepth 1 | wc -l) + 1)) packs"
	assertEquals "recipes that make items out of nothing" "" "$(grep -o 'dupe: .*' "$SHUNIT_TMPDIR/log")"
	assertEquals "recipes nothing puts in the recipe book" "" "$(grep -o 'locked: .*' "$SHUNIT_TMPDIR/log")"
	# known + harmless: matchas .txt notes, piglin heads condition of mob-heads-powers
	problems=$(grep -E '/(WARN|ERROR|FATAL)\]' "$SHUNIT_TMPDIR/log" |
		grep -vE 'Invalid path in datapack: [^ ]*\.txt, ignoring|validation problem in \{minecraft:gameplay/piglin_bartering@')
	[ -z "$problems" ] || fail "game complains, w/o stacktraces: $(grep -vE '^[[:space:]]+at |STDERR' "$SHUNIT_TMPDIR/log")"
}

testJarsPatched() {
	assertNotNull "no patched jars in minecraft.scm" "$patched"
	for jar in $patched; do
		assertTrue "patch-jar.java doesnt fit $jar" \
			"java $server/patch-jar.java '$cache/$jar' '$SHUNIT_TMPDIR/patched.jar'"
	done
}

# same classpath as own-plugin in minecraft.scm
testOwnPluginsCompile() {
	bsdtar -xf "$cache/purpur-server/purpur.jar" -C "$SHUNIT_TMPDIR" META-INF/libraries
	api=$cache/velocity/velocity.jar:$(find "$SHUNIT_TMPDIR/META-INF" -name '*.jar' | tr '\n' ':')
	for source in pack-fallback/PackFallback.java sort/Sort.java repair/Repair.java totem/Totem.java admin/Admin.java; do
		assertTrue "$source doesnt fit the servers" \
			"javac -proc:none -d '$SHUNIT_TMPDIR/classes' -cp '$api' $server/plugins/$source"
	done
}

. shunit2
