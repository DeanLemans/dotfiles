#!/bin/sh
# checks: guix/server/monitoring/alert.sh
# s6-setuidgid = runs it as is, curl = keeps the mail
oneTimeSetUp() {
	bin=$SHUNIT_TMPDIR/bin
	state=$SHUNIT_TMPDIR/state
	problems=$SHUNIT_TMPDIR/problems
	sent=$SHUNIT_TMPDIR/sent
	mkdir "$bin"
	printf '#!/bin/sh\nshift\nexec "$@"\n' > "$bin/s6-setuidgid"
	cat > "$bin/curl" << CURL
#!/bin/sh
[ -z "\${NO_INTERNET:-}" ] || exit 6
cat > "$sent"
CURL
	chmod +x "$bin"/*
	printf 'mail-from = "me@example.org"\nmail-rcpt = "you@example.org"\n' > "$SHUNIT_TMPDIR/config"
	printf '[ "$1" = problems ] && cat "%s"\n' "$problems" > "$SHUNIT_TMPDIR/server-status"
	sed "s|/run/secrets/alert-mail|$SHUNIT_TMPDIR/config|; s|/var/lib/server-alert|$state|" guix/server/monitoring/alert.sh > "$SHUNIT_TMPDIR/alert"
}

setUp() {
	rm -rf "$state"
	problems
}

problems() { # lines
	[ $# -eq 0 ] || printf '%s\n' "$@"
} > "$problems"

mail() { # 1 run, prints mail
	rm -f "$sent"
	PATH=$bin:$PATH sh "$SHUNIT_TMPDIR/alert" "$SHUNIT_TMPDIR/server-status" dean > /dev/null 2>&1 || echo "FAILED"
	[ ! -f "$sent" ] || cat "$sent"
}

testBrokenAndFixed() {
	assertEquals "all fine" "" "$(mail)"
	problems "$(printf '\033[0;90m│\033[0m purpur   \033[0;90m│\033[0m \033[0;91mConnection failed\033[0m \033[0;90m│\033[0m')"
	assertEquals "maybe a restart" "" "$(mail)"
	broken=$(mail)
	assertContains "$broken" "From: me@example.org"
	assertContains "$broken" "To: you@example.org"
	assertContains "$broken" "Subject: server broken: purpur Connection failed"
	assertEquals "only once" "" "$(mail)"
	problems
	assertEquals "maybe back for a moment" "" "$(mail)"
	fixed=$(mail)
	assertContains "$fixed" "Subject: server fixed"
	assertContains "$fixed" "purpur Connection failed"
	assertContains "$fixed" "nothing broken anymore"
	assertEquals "only once" "" "$(mail)"
}

testRestartDoesntMail() {
	for round in 1 2 3; do
		problems "purpur Connection failed"
		assertEquals "round $round" "" "$(mail)"
		problems
		assertEquals "round $round" "" "$(mail)"
	done
}

testAgeIsntNew() {
	problems "no server backup for 2 days, last: 2026-12-20 04:30, 47h ago. do smth"
	mail > /dev/null
	assertContains "$(mail)" "last: 2026-12-20 04:30. do smth"
	problems "no server backup for 2 days, last: 2026-12-20 04:30, 2d ago. do smth"
	assertEquals "" "$(mail)$(mail)"
}

testNoMonitIsntFixed() {
	problems "purpur Connection failed"
	assertContains "$(mail)$(mail)" "purpur"
	problems "monit not answering, as root: herd status monit"
	page=$(mail)$(mail)
	assertContains "$page" "broken: monit not answering"
	assertNotContains "$page" "fixed"
	problems "purpur Connection failed"
	page=$(mail)$(mail)
	assertContains "$page" "server fixed"
	assertContains "$page" "broken now
purpur"
}

testTriesAgain() {
	problems "purpur Connection failed"
	mail > /dev/null
	export NO_INTERNET=1
	assertEquals "FAILED" "$(mail)"
	assertEquals "FAILED" "$(mail)"
	unset NO_INTERNET
	assertContains "$(mail)" "server broken: purpur"
	problems
	mail > /dev/null
	export NO_INTERNET=1
	assertEquals "FAILED" "$(mail)"
	unset NO_INTERNET
	assertContains "$(mail)" "server fixed"
}

# crash = unknown, not all fixed
testCrashIsntFixed() {
	problems "purpur Connection failed"
	assertContains "$(mail)$(mail)" "purpur"
	rm "$problems"
	assertEquals "FAILED" "$(mail)"
	assertEquals "FAILED" "$(mail)"
}

. shunit2
