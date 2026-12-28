#!/bin/sh
# checks: guix/server/minecraft/mc-files.sh
# curl answers from saved responses
oneTimeSetUp() {
	bin=$SHUNIT_TMPDIR/bin
	responses=$SHUNIT_TMPDIR/responses
	mkdir "$bin" "$responses"
	# url = last argument, requests go in calls. no response = failed request
	cat > "$bin/curl" << EOF
#!/bin/sh
out=/dev/stdout
for url; do [ "\$last" != -o ] || out=\$url; last=\$url; done
echo "\$url" >> "$SHUNIT_TMPDIR/calls"
file=$responses/\$(printf '%s' "\$url" | tr -c 'A-Za-z0-9' _)
[ -f "\$file" ] || exit 22
cat "\$file" > "\$out"
EOF
	chmod +x "$bin/curl"

	hash_purpur=$(hash_of purpur)
	hash_core=$(hash_of core)
	hash_admin=$(hash_of admin)
	hash_marriage=$(hash_of marriage)
	hash_thing=$(hash_of thing)
	hash_thing_new=$(hash_of thing-new)
	hash_tools=$(hash_of tools)
	hash_tools_new=$(hash_of tools-new)
	cat > "$SHUNIT_TMPDIR/manifest" << EOF
# servers
$hash_purpur purpur-server/purpur.jar   https://api.purpurmc.org/v2/purpur/26.3/2662/download
$(hash_of velocity) velocity/velocity.jar   https://fill-data.papermc.io/v1/objects/abc/velocity-4.4.1-1.jar
#$(hash_of off) velocity/plugins/off.jar   https://example.org/off.jar
$hash_core purpur-server/plugins/vane-core.jar        https://github.com/oddlama/vane/releases/download/v1.23.0/vane-core-1.23.0.jar
$hash_admin purpur-server/plugins/vane-admin.jar       https://github.com/oddlama/vane/releases/download/v1.23.0/vane-admin-1.23.0.jar
$hash_marriage purpur-server/plugins/MarriageMaster.jar   https://github.com/GeorgH93/MarriageMaster/releases/download/v2.9.4/MarriageMaster-2.9.4-Standalone.jar
$(hash_of other) purpur-server/plugins/Other.jar        https://example.org/other.jar

# datapacks
$hash_thing world/datapacks/thing.zip   https://cdn.modrinth.com/data/T/versions/1/thing-1.0.zip
$(hash_of gone) world/datapacks/gone.zip   https://cdn.modrinth.com/data/G/versions/1/gone-1.0.zip
$hash_tools resourcepack/jakes-build-tools.zip   https://cdn.modrinth.com/data/J/versions/1/tools-resource-1.0.zip
EOF

	respond https://api.purpurmc.org/v2/purpur/26.3 '{"builds": {"latest": "2700"}}'
	respond https://api.purpurmc.org/v2/purpur/26.3/2700/download 'purpur 2700'
	# same kind of tag + asset name only: not weekly-, not vane-admin for vane-core
	respond 'https://api.github.com/repos/oddlama/vane/releases?per_page=20' '[
		{"draft": false, "tag_name": "weekly-2026.W51", "assets": [{"name": "vane-core-9.jar", "browser_download_url": "https://github.com/oddlama/vane/releases/download/weekly-2026.W51/vane-core-9.jar"}]},
		{"draft": true, "tag_name": "v1.25.0", "assets": [{"name": "vane-core-1.25.0.jar", "browser_download_url": "https://github.com/oddlama/vane/releases/download/v1.25.0/vane-core-1.25.0.jar"}]},
		{"draft": false, "tag_name": "v1.24.0", "assets": [
			{"name": "vane-admin-1.24.0.jar", "browser_download_url": "https://github.com/oddlama/vane/releases/download/v1.24.0/vane-admin-1.24.0.jar"},
			{"name": "vane-core-1.24.0.jar", "browser_download_url": "https://github.com/oddlama/vane/releases/download/v1.24.0/vane-core-1.24.0.jar"}]}]'
	respond https://github.com/oddlama/vane/releases/download/v1.24.0/vane-core-1.24.0.jar 'core 1.24.0'
	respond https://github.com/oddlama/vane/releases/download/v1.24.0/vane-admin-1.24.0.jar 'admin 1.24.0'
	# -Standalone.jar, not the plain jar
	respond 'https://api.github.com/repos/GeorgH93/MarriageMaster/releases?per_page=20' '[
		{"draft": false, "tag_name": "v2.9.5", "assets": [
			{"name": "MarriageMaster-2.9.5.jar", "browser_download_url": "https://github.com/GeorgH93/MarriageMaster/releases/download/v2.9.5/MarriageMaster-2.9.5.jar"},
			{"name": "MarriageMaster-2.9.5-Standalone.jar", "browser_download_url": "https://github.com/GeorgH93/MarriageMaster/releases/download/v2.9.5/MarriageMaster-2.9.5-Standalone.jar"}]}]'
	respond https://github.com/GeorgH93/MarriageMaster/releases/download/v2.9.5/MarriageMaster-2.9.5-Standalone.jar 'marriage 2.9.5'
	respond https://api.modrinth.com/v2/version_files/update "{\"$hash_thing\": {\"version_number\": \"2.0\",
		\"date_published\": \"2026-12-01T00:00:00Z\", \"files\": [{\"primary\": true,
		\"url\": \"https://cdn.modrinth.com/data/T/versions/2/thing-2.0.zip\", \"hashes\": {\"sha512\": \"$hash_thing_new\"}}]},
		\"$hash_tools\": {\"version_number\": \"2.0\", \"date_published\": \"2026-12-01T00:00:00Z\", \"files\": [
			{\"primary\": true, \"url\": \"https://cdn.modrinth.com/data/J/versions/2/tools-data-2.0.zip\", \"hashes\": {\"sha512\": \"$(hash_of tools-data-new)\"}},
			{\"primary\": false, \"file_type\": \"required-resource-pack\",
				\"url\": \"https://cdn.modrinth.com/data/J/versions/2/tools-resource-2.0.zip\", \"hashes\": {\"sha512\": \"$hash_tools_new\"}}]}}"
	respond https://api.modrinth.com/v2/version_files "{\"$hash_thing\": {\"version_number\": \"1.0\",
		\"date_published\": \"2026-01-01T00:00:00Z\", \"project_id\": \"P\"},
		\"$hash_tools\": {\"version_number\": \"1.0\", \"date_published\": \"2026-01-01T00:00:00Z\", \"project_id\": \"J\",
		\"files\": [{\"file_type\": \"required-resource-pack\", \"hashes\": {\"sha512\": \"$hash_tools\"}}]}}"
	respond https://api.modrinth.com/v2/projects '[{"id": "P", "slug": "thing"}]'
}

hash_of() { # name: a fake sha512
	printf '%s' "$1" | sha512sum | cut -d' ' -f1
}

respond() { # url body
	printf '%s\n' "$2" > "$responses/$(printf '%s' "$1" | tr -c 'A-Za-z0-9' _)"
}

files() { # mode
	: > "$SHUNIT_TMPDIR/calls"
	PATH=$bin:$PATH sh guix/server/minecraft/mc-files.sh "$1" "$SHUNIT_TMPDIR/manifest.copy"
}

line_of() { # path: the check line of it
	grep "^$1	" "$SHUNIT_TMPDIR/out"
}

setUp() {
	cp "$SHUNIT_TMPDIR/manifest" "$SHUNIT_TMPDIR/manifest.copy"
}

testCheck() {
	files check > "$SHUNIT_TMPDIR/out" || fail "check failed"
	tab=$(printf '\t')
	assertEquals "purpur-server/purpur.jar${tab}build 2662${tab}NEWER: build 2700${tab}https://purpurmc.org/download/purpur" \
		"$(line_of purpur-server/purpur.jar)"
	assertEquals "purpur-server/plugins/vane-core.jar${tab}v1.23.0${tab}NEWER: v1.24.0${tab}https://github.com/oddlama/vane/releases" \
		"$(line_of purpur-server/plugins/vane-core.jar)"
	assertContains "$(line_of purpur-server/plugins/MarriageMaster.jar)" "NEWER: v2.9.5"
	assertEquals "world/datapacks/thing.zip${tab}1.0${tab}NEWER: 2.0${tab}https://modrinth.com/project/thing" \
		"$(line_of world/datapacks/thing.zip)"
	assertContains "$(line_of purpur-server/plugins/Other.jar)" "${tab}check by hand${tab}"
	assertContains "$(line_of world/datapacks/gone.zip)" "${tab}GONE${tab}"
	# no answer for velocity ∴ only that line fails
	assertContains "$(line_of velocity/velocity.jar)" "${tab}NOT CHECKED${tab}"
	assertNull "commented line checked" "$(line_of velocity/plugins/off.jar)"
	# github allows 60 requests an hour w/o login
	assertEquals 1 "$(grep -c 'api.github.com/repos/oddlama/vane/' "$SHUNIT_TMPDIR/calls")"
	assertEquals "check changed the file" "" "$(diff "$SHUNIT_TMPDIR/manifest" "$SHUNIT_TMPDIR/manifest.copy")"
}

# other columns + lines stay
testUpdate() {
	files update > /dev/null || fail "update failed"
	expected=$(sed \
		-e "s|^$hash_purpur\(.*\)/2662/download$|$(hash_of 'purpur 2700
')\1/2700/download|" \
		-e "s|^$hash_core\(.*\)v1.23.0/vane-core-1.23.0.jar$|$(hash_of 'core 1.24.0
')\1v1.24.0/vane-core-1.24.0.jar|" \
		-e "s|^$hash_admin\(.*\)v1.23.0/vane-admin-1.23.0.jar$|$(hash_of 'admin 1.24.0
')\1v1.24.0/vane-admin-1.24.0.jar|" \
		-e "s|^$hash_marriage\(.*\)v2.9.4/MarriageMaster-2.9.4-Standalone.jar$|$(hash_of 'marriage 2.9.5
')\1v2.9.5/MarriageMaster-2.9.5-Standalone.jar|" \
		-e "s|^$hash_thing\(.*\)/1/thing-1.0.zip$|$hash_thing_new\1/2/thing-2.0.zip|" \
		-e "s|^$hash_tools\(.*\)/1/tools-resource-1.0.zip$|$hash_tools_new\1/2/tools-resource-2.0.zip|" \
		"$SHUNIT_TMPDIR/manifest")
	assertEquals "$expected" "$(cat "$SHUNIT_TMPDIR/manifest.copy")"
}

# else hash of an empty file goes in the list
testFailedDownloadStays() {
	response=$responses/$(printf '%s' https://api.purpurmc.org/v2/purpur/26.3/2700/download | tr -c 'A-Za-z0-9' _)
	mv "$response" "$SHUNIT_TMPDIR/gone"
	output=$(files update 2>&1)
	mv "$SHUNIT_TMPDIR/gone" "$response"
	assertContains "$output" "failed, stays"
	assertContains "$(cat "$SHUNIT_TMPDIR/manifest.copy")" "$hash_purpur purpur-server/purpur.jar"
}

. shunit2
