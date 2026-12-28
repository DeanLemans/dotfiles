#!/bin/sh
# checks: home/dot_local/bin/executable_server-apply
# only the end, where it asks to restart minecraft
oneTimeSetUp() {
	calls=$SHUNIT_TMPDIR/calls
	{
		echo 'set -eu; sleep() { :; }; follower='
		sed -n '/^trap - EXIT$/,$p' home/dot_local/bin/executable_server-apply |
			sed "s|/etc/minecraft/mc|$SHUNIT_TMPDIR/mc|; s/\[ -t 0 \]/true/"
	} > "$SHUNIT_TMPDIR/ask.sh"
	assertContains "$(cat "$SHUNIT_TMPDIR/ask.sh")" "$SHUNIT_TMPDIR/mc"
	cat > "$SHUNIT_TMPDIR/mc" << 'MC'
echo "$*" >> "$CALLS"
case $1 in
	state) echo "$STATE" ;;
	players) echo "$PLAYERS" ;;
	restart) exit "$RESTART" ;;
esac
MC
}

ask() { # answer, players, state, exit code of restart: what it asks mc
	: > "$calls"
	printf '%s' "$1" |
		CALLS=$calls PLAYERS=$2 STATE=${3:-running} RESTART=${4:-0} sh "$SHUNIT_TMPDIR/ask.sh" > /dev/null
	paste -s -d , "$calls"
}

closed='state purpur,cmd purpur whitelist on,players'

testNobodyOnlineDoesntAsk() {
	assertEquals "$closed,restart" "$(ask "" 0)"
}

testClosedWhileItAsks() {
	assertEquals "$closed,restart" "$(ask "y
" 2)"
	assertEquals "$closed,cmd purpur whitelist off" "$(ask "n
" 2)"
	assertEquals "terminal closed" "$closed,cmd purpur whitelist off" "$(ask "" 2)"
}

testFailedRestartOpensAgain() {
	assertEquals "$closed,restart,cmd purpur whitelist off" "$(ask "" 0 running 1)"
}

testNotRunning() {
	assertEquals "state purpur" "$(ask "" 0 stopped)"
}

. shunit2
