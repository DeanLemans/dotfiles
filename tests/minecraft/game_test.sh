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
	patched=$(grep -v '^#' "$server/patched-files.txt")
	packs=$SHUNIT_TMPDIR/packs
	mkdir "$packs"
	grep -v '^#' "$manifest" > "$SHUNIT_TMPDIR/lines"
	while read -r hash path url; do
		case $path in
			world/datapacks/*) ;;
			purpur-server/purpur.jar | velocity/velocity.jar | purpur-server/plugins/ImageFrame.jar) ;;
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
	made=$own-generated
	cp -r "$own" "$made" "$packs"
	for pack in $(printf '%s\n' "$patched" | grep '^world/datapacks/'); do
		java "$server/patch-jar.java" "$cache/$pack" "$packs/${pack##*/}" || fail "patch-jar.java doesnt fit $pack"
	done
	assertEquals "collection checks every tick" 0 "$(bsdtar -xOf "$packs/mob-heads.zip" '*data/mob_heads/advancement/collection/*' | grep -c '"minecraft:tick"')"
	assertContains "NamedMobs.java sets another tag than name-tag-drops wants" \
		"$(bsdtar -xOf "$packs/name-tag-drops.zip" 'overlay-*/data/name_tag_drops/loot_table/name_tag.json')" \
		"$(sed -n 's/.* NAMED = "\(.*\)";/\1/p' "$server/plugins/server-tweaks/NamedMobs.java")"
	assertContains "sheep keep their name tag" "$(cat "$made/data/minecraft/loot_table/entities/sheep.json")" name_tag_drops:name_tag
	# vane adds its enchantments in code ∴ stand-ins, else tags w/ them dont load
	vane=$packs/vane/data/vane_enchantments/enchantment
	mkdir -p "$vane"
	cp "$own/pack.mcmeta" "$packs/vane"
	bsdtar -xOf "$(find "$SHUNIT_TMPDIR/game" -name 'server-*.jar')" data/minecraft/enchantment/unbreaking.json > "$SHUNIT_TMPDIR/enchantment.json"
	jq -r '.values[] | select(startswith("vane_enchantments:")) | sub(".*:"; "")' \
		"$made/data/minecraft/tags/enchantment/in_enchanting_table.json" |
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
	assertNotNull "nothing in patched-files.txt" "$patched"
	for jar in $patched; do
		assertTrue "patch-jar.java doesnt fit $jar" \
			"java $server/patch-jar.java '$cache/$jar' '$SHUNIT_TMPDIR/patched.jar'"
	done
}

# same classpath as own-plugin in minecraft.scm
testOwnPluginsCompile() {
	bsdtar -xf "$cache/purpur-server/purpur.jar" -C "$SHUNIT_TMPDIR" META-INF/libraries
	api=$cache/velocity/velocity.jar:$(find "$SHUNIT_TMPDIR/META-INF" -name '*.jar' | tr '\n' ':')
	for plugin in "$server"/plugins/*; do
		name=${plugin##*/}
		assertContains "not in minecraft.scm" "$(cat "$server/minecraft.scm")" "/$name.jar\""
		assertTrue "$name doesnt fit the servers" \
			"javac -proc:none -d '$SHUNIT_TMPDIR/classes/$name' -cp '$api' '$plugin'/*.java"
	done
}

# 1 exception in onEnable = purpur turns the whole plugin off, compiling doesnt see that
testServerTweaksStarts() {
	start=$SHUNIT_TMPDIR/start
	mkdir -p "$start/cache" "$start/plugins/ImageFrame"
	bsdtar -xOf "$cache/purpur-server/plugins/ImageFrame.jar" config.yml > "$start/plugins/ImageFrame/config.yml"
	# only unpacks the server code, starts nothing. w/o vanilla in cache/ it downloads it again
	version=$(sed -n 's|.*/v2/purpur/\([^/]*\)/.*|\1|p' "$manifest")
	cp "$cache/vanilla.jar" "$start/cache/mojang_$version.jar"
	(cd "$start" && java -Dpaperclip.patchonly=true -jar "$cache/purpur-server/purpur.jar") > "$start/log" 2>&1 || fail "cant unpack purpur: $(cat "$start/log")"
	code=$(find "$start/versions" "$start/libraries" -name '*.jar' | tr '\n' ':')
	javac -proc:none -d "$start" -cp "$code" tests/minecraft/StartPlugin.java || fail "StartPlugin.java doesnt fit purpur"
	plugin=$PWD/$server/plugins/server-tweaks/plugin.yml
	# game writes logs/ where it runs
	(cd "$start" && java -cp "$start:$code" StartPlugin "$SHUNIT_TMPDIR/classes/server-tweaks" "$plugin" plugins) > "$start/log" 2>&1
	assertEquals "server-tweaks crashes on start: $(grep -v WARN "$start/log")" started "$(tail -n 1 "$start/log")"
}

# whole page would flood chat
testStatusInChatIsShort() {
	cat > "$SHUNIT_TMPDIR/ShowStatus.java" << 'EOF'
class ShowStatus {
	static void main(String[] page) {
		ChatQuestions.forPlayers(java.util.List.of(page)).forEach(System.out::println);
	}
}
EOF
	classes=$SHUNIT_TMPDIR/classes/server-tweaks
	javac -proc:none -d "$classes" -cp "$classes:$api" "$SHUNIT_TMPDIR/ShowStatus.java" || fail "ChatQuestions.forPlayers is gone"
	assertEquals "$(printf 'written 2026-12-22 12:00:00, every 10 min\nlast backup: 2026-12-22 03:00\nminecraft 26.3, players online: 1\npurpur running')" \
		"$(java -cp "$classes:$api" ShowStatus 'written 2026-12-22 12:00:00, every 10 min' 'last backup: 2026-12-22 03:00' \
			'minecraft 26.3, players online: 1' 'purpur plugins' '  purpur      running' '  purpur  build 2662  ok' '  LuckPerms   5.5  ok')"
}

# 8th goon within a minute = too much, most prayers get struck, big pictures keep about their shape
testGoonLimitAndImageSize() {
	cat > "$SHUNIT_TMPDIR/ShowLimits.java" << 'EOF'
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.UUID;

class ShowLimits {
	static void main(String[] sizes) {
		for (var seconds : new int[] {8, 20}) {
			var times = List.<Instant>of();
			for (var goon = 0; goon < 8; goon++) times = Goon.recent(times, Instant.ofEpochSecond(goon * seconds));
			System.out.println("every " + seconds + "s: " + times.size());
		}
		var two = List.of("a", "b");
		var struck = Pray.mostPrayedFor(Map.of(new UUID(0, 1), two, new UUID(0, 2), List.of("c"), new UUID(0, 3), two));
		System.out.println("struck: " + struck.stream().map(UUID::getLeastSignificantBits).sorted().toList());
		for (var size : sizes) {
			var sides = size.split("x");
			System.out.println(size + " > " + ImageSize.smaller(new ImageSize.Size(Integer.parseInt(sides[0]), Integer.parseInt(sides[1])), 16));
		}
	}
}
EOF
	classes=$SHUNIT_TMPDIR/classes/server-tweaks
	javac -proc:none -d "$classes" -cp "$classes:$api" "$SHUNIT_TMPDIR/ShowLimits.java" || fail "Goon.recent, Pray.mostPrayedFor or ImageSize.smaller is gone"
	assertEquals "$(printf 'every 8s: 8\nevery 20s: 3\nstruck: [1, 3]\n4x4 > 4x4\n6x2 > 6x2\n8x2 > 6x2\n7x3 > 6x2\n12x12 > 4x4\n100x1 > 6x1\n9999x9999 > 4x4')" \
		"$(java -cp "$classes:$api" ShowLimits 4x4 6x2 8x2 7x3 12x12 100x1 9999x9999)"
}

. shunit2
