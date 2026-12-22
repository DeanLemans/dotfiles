#!/bin/sh
# guix/server/minecraft-files.txt: minecraft.scm only fails on a bad line in the server build, minutes later
oneTimeSetUp() {
	grep -v '^#' guix/server/minecraft-files.txt | grep -v '^ *$' > "$SHUNIT_TMPDIR/lines"
}

testLineFormat() {
	bad=$(awk 'NF != 3 || $1 !~ /^[0-9a-f]+$/ || length($1) != 128 || $3 !~ /^https:\/\//' "$SHUNIT_TMPDIR/lines")
	assertEquals "not: sha512 path https-url" "" "$bad"
}

testPathsUnique() {
	assertEquals "listed twice" "" "$(awk '{ print $2 }' "$SHUNIT_TMPDIR/lines" | sort | uniq -d)"
	# enable/disable = move the line, never both
	assertEquals "enabled + available" "" "$(awk '$2 ~ /datapacks/ { sub(/.*\//, "", $2); print $2 }' "$SHUNIT_TMPDIR/lines" | sort | uniq -d)"
}

# paths mc-deploy.sh deploys or keeps ([^/] = its globs), anything else it deletes or never puts there
testPathsDeployed() {
	bad=$(awk '$2 !~ /^(purpur-server\/purpur|velocity\/velocity|(purpur-server|velocity)\/plugins\/[^\/]+|velocity\/plugins\/[^\/]+\/extensions\/[^\/]+)\.jar$/ &&
		$2 !~ /^(world\/datapacks|datapacks-available|resourcepack)\/[^\/]+\.zip$/ { print $2 }' "$SHUNIT_TMPDIR/lines")
	assertEquals "path mc-deploy.sh doesnt know" "" "$bad"
}

# mc status + mc-files.sh take the minecraft version from it
testOnePurpurLine() {
	assertEquals 1 "$(grep -c 'api\.purpurmc\.org/v2/purpur/[^/]*/' "$SHUNIT_TMPDIR/lines")"
}

# mc-server-pack.sh made parts of the server pack from these zips
testServerPackFromTheseZips() {
	made_from=guix/server/minecraft/world/datapacks/server/made-from.txt
	assertTrue "no made-from.txt in the server pack" "[ -s $made_from ]"
	awk '$2 ~ /^world\/datapacks\/[^\/]+\.zip$/ || $2 == "resourcepack/vane.zip" { print $1, $2 }' "$SHUNIT_TMPDIR/lines" | sort > "$SHUNIT_TMPDIR/listed"
	grep -v '^#' "$made_from" | sort > "$SHUNIT_TMPDIR/made"
	assertEquals "run: sh guix/server/mc-server-pack.sh guix/server/minecraft-files.txt" "" "$(diff "$SHUNIT_TMPDIR/listed" "$SHUNIT_TMPDIR/made")"
}

. shunit2
