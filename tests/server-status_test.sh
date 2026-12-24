#!/bin/sh
# monit answers w/ colors + box lines, services run it w/o locale
oneTimeSetUp() {
	bin=$SHUNIT_TMPDIR/bin
	mkdir "$bin"
	printf '#!/bin/sh\ncat "%s/summary"\n' "$SHUNIT_TMPDIR" > "$bin/curl"
	chmod +x "$bin/curl"
	sed "s|^PATH=.*||; s|/var/log/server-|$SHUNIT_TMPDIR/|g" \
		home/dot_local/bin/executable_server-status > "$SHUNIT_TMPDIR/server-status"
}

row() { # name status
	printf '\033[0;90m│\033[0m %-10s\033[0;90m│\033[0m \033[0;92m%-14s\033[0m\033[0;90m│\033[0m\n' "$1" "$2"
}

server_status() { # arguments
	LC_ALL=C PATH=$bin:$PATH sh "$SHUNIT_TMPDIR/server-status" "$@"
}

testRowsStay() {
	{
		echo '┌────┬────┐'
		row sshd OK
		echo '└────┴────┘'
	} > "$SHUNIT_TMPDIR/summary"
	assertEquals "$(row sshd OK)" "$(server_status system)"
}

testProblems() {
	for status in OK 'Not monitored' Waiting Initializing; do row fine "$status"; done > "$SHUNIT_TMPDIR/summary"
	echo "ok 2026-12-24 00:15, abc" > "$SHUNIT_TMPDIR/apply.status"
	assertEquals "nothing broken" "" "$(server_status problems)"
	row purpur 'Connection failed' >> "$SHUNIT_TMPDIR/summary"
	echo "failed 2026-12-24 00:15, reconfigure" > "$SHUNIT_TMPDIR/apply.status"
	assertEquals "$(row purpur 'Connection failed')
last apply: failed 2026-12-24 00:15, reconfigure" "$(server_status problems)"
}

. shunit2
