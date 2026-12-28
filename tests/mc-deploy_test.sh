#!/bin/sh
# checks: guix/server/minecraft/mc-deploy.sh
# ⚠ mc-deploy.sh deletes files ∴ only what repo dropped may go
oneTimeSetUp() {
	etc=$SHUNIT_TMPDIR/etc
	data=$SHUNIT_TMPDIR/data
	# copy w/ test folders ≠ server paths
	sed -e "s|/etc/minecraft|$etc|g" -e "s|/run/secrets|$SHUNIT_TMPDIR/secrets|g" guix/server/minecraft/mc-deploy.sh > "$SHUNIT_TMPDIR/mc-deploy.sh"
	if grep -q -e /etc/minecraft -e /run/secrets "$SHUNIT_TMPDIR/mc-deploy.sh"; then fail "server paths left in mc-deploy.sh"; fi
}

setUp() {
	rm -rf "$etc" "$data" "$SHUNIT_TMPDIR/secrets" "$SHUNIT_TMPDIR/source"
	mkdir -p "$etc/configs" "$data" "$SHUNIT_TMPDIR/secrets" "$SHUNIT_TMPDIR/source"
	echo "export MC_DATA_DIR=$data" > "$etc/env"
	: > "$etc/downloads"
	echo forwarding-secret > "$SHUNIT_TMPDIR/secrets/mc-forwarding-secret"
	echo management-secret > "$SHUNIT_TMPDIR/secrets/mc-management-secret"
}

deploy() { # server
	sh "$SHUNIT_TMPDIR/mc-deploy.sh" "$1" > "$SHUNIT_TMPDIR/out" 2>&1
}

download() { # destination: a store file + its line in downloads
	source=$SHUNIT_TMPDIR/source/$(echo "$1" | tr / -)
	echo "$1" > "$source"
	echo "$source $1" >> "$etc/downloads"
}

config() { # path content: a file of the repos guix/server/minecraft/files
	mkdir -p "$etc/configs/${1%/*}"
	printf '%s\n' "$2" > "$etc/configs/$1"
}

existing() { # path: a file the server already has
	mkdir -p "$data/${1%/*}"
	echo old > "$data/$1"
}

testDownloadsAndUnlistedJars() {
	download purpur-server/plugins/new.jar
	download velocity/plugins/proxy.jar
	existing purpur-server/plugins/dropped.jar
	existing purpur-server/plugins/data.yml
	deploy purpur || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals purpur-server/plugins/new.jar "$(cat "$data/purpur-server/plugins/new.jar")"
	assertFalse "dropped jar stays" "[ -e '$data/purpur-server/plugins/dropped.jar' ]"
	assertTrue "plugin data is removed" "[ -e '$data/purpur-server/plugins/data.yml' ]"
	assertFalse "velocity file in a purpur deploy" "[ -e '$data/velocity/plugins/proxy.jar' ]"
}

testOwnDatapacksMirrorTheRepo() {
	download world/datapacks/listed.zip
	config world/datapacks/server/pack.mcmeta '{}'
	config world/datapacks/server/data/server/function/kept.mcfunction 'say hi'
	existing world/datapacks/server/data/server/function/dropped.mcfunction
	existing world/datapacks/old/pack.mcmeta
	existing world/datapacks/unlisted.zip
	deploy purpur || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals 'say hi' "$(cat "$data/world/datapacks/server/data/server/function/kept.mcfunction")"
	assertFalse "file the repo dropped stays" "[ -e '$data/world/datapacks/server/data/server/function/dropped.mcfunction' ]"
	assertFalse "pack the repo dropped stays" "[ -e '$data/world/datapacks/old' ]"
	assertTrue "listed zip is removed" "[ -e '$data/world/datapacks/listed.zip' ]"
	assertFalse "unlisted zip stays" "[ -e '$data/world/datapacks/unlisted.zip' ]"
}

testSecretsFilledPrivate() {
	config velocity/forwarding.secret '@MC_FORWARDING_SECRET@'
	deploy velocity || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals forwarding-secret "$(cat "$data/velocity/forwarding.secret")"
	assertEquals -rw------- "$(ls -l "$data/velocity/forwarding.secret" | cut -c1-10)"
}

testNoSecretFails() {
	rm "$SHUNIT_TMPDIR/secrets/mc-management-secret"
	assertFalse "deploy w/o secret" "deploy purpur"
	assertContains "$(cat "$SHUNIT_TMPDIR/out")" mc-management-secret
}

testUnknownServerFails() {
	assertFalse "deploy of an unknown server" "deploy paper"
}

# key repo dropped goes back to server default
testOverridesMerge() {
	file=purpur-server/plugins/Thing/settings.json
	mkdir -p "$data/${file%/*}"
	echo '{"own": 1, "view": 10, "motd": "server"}' > "$data/$file"
	config "$file" '{"view": 8, "motd": "repo"}'
	deploy purpur || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals '{"motd":"repo","own":1,"view":8}' "$(jq -cS . "$data/$file")"
	config "$file" '{"motd": "repo"}'
	deploy purpur || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals '{"motd":"repo","own":1}' "$(jq -cS . "$data/$file")"
}

# 1 broken config doesnt keep server down, but server-status says it
testBrokenConfigKeepsOldOne() {
	file=purpur-server/plugins/Thing/settings.json
	existing "$file" # = not json
	config "$file" '{"motd": "repo"}'
	download purpur-server/plugins/new.jar
	deploy purpur || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals old "$(cat "$data/$file")"
	assertTrue "rest isnt deployed" "[ -e '$data/purpur-server/plugins/new.jar' ]"
	assertContains "$(cat "$data/.deploy-problems-purpur")" "cant merge $file"
	assertFalse "override counts as merged" "[ -e '$data/.mc-overrides/$file' ]"
	echo '{}' > "$data/$file"
	deploy purpur || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertFalse "still a problem" "[ -e '$data/.deploy-problems-purpur' ]"
}

testBrokenConfigWithSecretFails() {
	existing purpur-server/settings.json
	config purpur-server/settings.json '{"secret": "@MC_FORWARDING_SECRET@"}'
	assertFalse "starts w/o secret" "deploy purpur"
}

. shunit2
