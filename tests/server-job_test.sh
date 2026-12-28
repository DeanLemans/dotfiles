#!/bin/sh
# checks: guix/server/server-job.sh
# around every timer of server ∴ broken job has to end up in its status file
oneTimeSetUp() {
	sed "s|/var/log/|$SHUNIT_TMPDIR/|; s|/run/|$SHUNIT_TMPDIR/|" guix/server/server-job.sh > "$SHUNIT_TMPDIR/server-job.sh"
	status=$SHUNIT_TMPDIR/server-test.status
}

setUp() { rm -f "$status"; }

job() { # limit command...
	sh "$SHUNIT_TMPDIR/server-job.sh" test "$@" 2>&1
}

testOk() {
	assertEquals "its output stays" hi "$(job 5s echo hi)"
	assertContains "$(cat "$status")" "ok 2"
}

# shepherd starts it w/ nearly empty environment
testHttpsFindsCertificates() {
	assertEquals "/etc/ssl/certs/ca-certificates.crt /etc/ssl/certs" \
		"$(env -i PATH="$PATH" sh "$SHUNIT_TMPDIR/server-job.sh" test 5s sh -c 'echo "$SSL_CERT_FILE $SSL_CERT_DIR"')"
}

# alert.sh only mails line thats same 2x
testFailedKeepsFirstDate() {
	assertFalse "job 5s false"
	assertContains "$(cat "$status")" "failed since "
	echo "failed since 2026-12-24 03:00, why" > "$status"
	touch -d 2026-12-24 "$status"
	assertFalse "job 5s false"
	assertEquals "failed since 2026-12-24 03:00, why" "$(cat "$status")"
	assertTrue "looks like it never ran" "[ -n \"\$(find '$status' -mmin -1)\" ]"
	job 5s true
	assertContains "$(cat "$status")" "ok 2"
}

testHungJobIsStopped() {
	assertContains "$(job 1s sleep 30)" "took longer than 1s"
	assertContains "$(cat "$status")" "failed since "
}

testNotTwiceAtOnce() {
	job 5s sleep 2 > /dev/null &
	sleep 0.5
	assertEquals "test: still running" "$(job 5s echo hi)"
	wait
	assertContains "$(cat "$status")" "ok 2"
}

# restart by server-apply
testStoppedIsntFailed() {
	sh "$SHUNIT_TMPDIR/server-job.sh" test 30s sleep 30 &
	pid=$!
	sleep 0.5
	kill "$pid"
	wait "$pid"
	assertFalse "stop counts as result" "[ -e '$status' ]"
	assertEquals "lock is free again" hi "$(job 5s echo hi)"
}

. shunit2
