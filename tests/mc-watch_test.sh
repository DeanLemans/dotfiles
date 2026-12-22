#!/bin/sh
# guix/server/mc-watch.sh: players type the chat ∴ only a real !command gets an answer
oneTimeSetUp() {
	bin=$SHUNIT_TMPDIR/bin
	mkdir "$bin"
	# tail = the server log, mc = the console
	printf '#!/bin/sh\ncat "%s/log"\n' "$SHUNIT_TMPDIR" > "$bin/tail"
	printf '#!/bin/sh\necho "$*" >> "%s/console"\n' "$SHUNIT_TMPDIR" > "$bin/mc"
	chmod +x "$bin/tail" "$bin/mc"
	printf 'written 2026-12-22 12:00:00, every 10 min\nlast backup: 2026-12-22 03:00\n' > "$SHUNIT_TMPDIR/server-status.txt"
	sed "/^\. \/etc\/minecraft\/env$/d; s|sh /etc/minecraft/mc |mc |; s|/run/server-status.txt|$SHUNIT_TMPDIR/server-status.txt|" \
		guix/server/mc-watch.sh > "$SHUNIT_TMPDIR/mc-watch.sh"
}

# the console lines the watcher types for these log lines
answers() {
	printf '%s\n' "$@" > "$SHUNIT_TMPDIR/log"
	: > "$SHUNIT_TMPDIR/console"
	HOME=$SHUNIT_TMPDIR PATH=$bin:$PATH sh "$SHUNIT_TMPDIR/mc-watch.sh"
	grep tellraw "$SHUNIT_TMPDIR/console"
}

chat='[12:00:00] [Async Chat Thread - #1/INFO]:'

testCommandIsAnswered() {
	assertContains "$(answers "$chat <Dean> !backup")" "tellraw Dean \"last backup: "
	assertContains "$(answers "$chat [Not Secure] <.Bedrock_1> !backup")" "tellraw .Bedrock_1 "
	# the chat format on the server (chat plugin)
	assertContains "$(answers "$chat [Not Secure] valrius: !backup")" "tellraw valrius \"last backup: "
	assertContains "$(answers "$chat .Bedrock_1: !status")" "tellraw .Bedrock_1 "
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
