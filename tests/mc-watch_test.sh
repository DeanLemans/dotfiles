#!/bin/sh
# players type chat ∴ only real !command gets answer
oneTimeSetUp() {
	bin=$SHUNIT_TMPDIR/bin
	mkdir "$bin"
	# tail = server log, mc = console
	printf '#!/bin/sh\ncat "%s/log"\n' "$SHUNIT_TMPDIR" > "$bin/tail"
	printf '#!/bin/sh\necho "$*" >> "%s/console"\n' "$SHUNIT_TMPDIR" > "$bin/mc"
	chmod +x "$bin/tail" "$bin/mc"
	printf 'written 2026-12-22 12:00:00, every 10 min\nlast backup: 2026-12-22 03:00\nminecraft 26.3, players online: 1\npurpur plugins\n  purpur      running\n  purpur  build 2662  ok\n  LuckPerms   5.5  ok\n    https://luckperms.net\n' > "$SHUNIT_TMPDIR/server-status.txt"
	sed "/^\. \/etc\/minecraft\/env$/d; s|sh /etc/minecraft/mc |mc |; s|/run/server-status.txt|$SHUNIT_TMPDIR/server-status.txt|" \
		guix/server/minecraft/mc-watch.sh > "$SHUNIT_TMPDIR/mc-watch.sh"
}

# log lines > console lines
answers() {
	printf '%s\n' "$@" > "$SHUNIT_TMPDIR/log"
	: > "$SHUNIT_TMPDIR/console"
	HOME=$SHUNIT_TMPDIR PATH=$bin:$PATH sh "$SHUNIT_TMPDIR/mc-watch.sh"
	cat "$SHUNIT_TMPDIR/console"
}

chat='[12:00:00] [Async Chat Thread - #1/INFO]:'

testCommandIsAnswered() {
	assertContains "$(answers "$chat <Dean> !backup")" "tellraw Dean \"last backup: "
	assertContains "$(answers "$chat [Not Secure] <.Bedrock_1> !backup")" "tellraw .Bedrock_1 "
	# format of chat plugin
	assertContains "$(answers "$chat [Not Secure] Alice: !backup")" "tellraw Alice \"last backup: "
	assertContains "$(answers "$chat .Bedrock_1: !status")" "tellraw .Bedrock_1 "
}

testHelpOpensDialog() {
	assertEquals "cmd purpur dialog show .Bedrock_1 welcome:help" "$(answers "$chat <.Bedrock_1> !help")"
	assertTrue "no such dialog" "[ -f guix/server/minecraft/files/world/datapacks/server/data/welcome/dialog/help.json ]"
}

testStatusIsShort() {
	status=$(answers "$chat <Dean> !status")
	assertContains "$status" '"minecraft 26.3, players online: 1"'
	assertContains "$status" '"purpur running"'
	assertNotContains "plugin list floods chat" "$status" LuckPerms
	assertNotContains "$status" luckperms.net
	assertNotContains "$status" 'build 2662'
	assertNotContains "$status" 'purpur plugins'
}

testEverythingElseIsIgnored() {
	for line in \
		"$chat <Dean> hi !backup" \
		"$chat <Dean> !backup now" \
		"$chat <Dean> !stop" \
		"$chat <a b> !backup" \
		"$chat <@a> !backup" \
		"$chat <Eve> $chat <Dean> !backup" \
		"$chat Eve: Dean: !backup" \
		"$chat Eve: <Dean> !backup" \
		"$chat Dean:!backup" \
		"$chat [Not Secure] Eve: $chat Dean: !backup" \
		'[12:00:00] [Server thread/INFO]: <Dean> !backup'; do
		assertEquals "$line" "" "$(answers "$line")"
	done
}

. shunit2
