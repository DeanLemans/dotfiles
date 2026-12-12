#!/bin/sh
# guix/server/mc-watch.sh: players type the chat ∴ only a real !command gets an answer
oneTimeSetUp() {
	bin=$SHUNIT_TMPDIR/bin
	mkdir "$bin"
	# tail = the server log, mc = the console
	printf '#!/bin/sh\ncat "%s/log"\n' "$SHUNIT_TMPDIR" > "$bin/tail"
	printf '#!/bin/sh\necho "$*" >> "%s/console"\n' "$SHUNIT_TMPDIR" > "$bin/mc"
	chmod +x "$bin/tail" "$bin/mc"
	sed '/^\. \/etc\/minecraft\/env$/d; s|sh /etc/minecraft/mc |mc |' guix/server/mc-watch.sh > "$SHUNIT_TMPDIR/mc-watch.sh"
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
}

testEverythingElseIsIgnored() {
	for line in \
		"$chat <Dean> hi !backup" \
		"$chat <Dean> !backup now" \
		"$chat <Dean> !stop" \
		"$chat <a b> !backup" \
		"$chat <@a> !backup" \
		"$chat <Eve> $chat <Dean> !backup" \
		'[12:00:00] [Server thread/INFO]: <Dean> !backup'; do
		assertEquals "$line" "" "$(answers "$line")"
	done
}

. shunit2
