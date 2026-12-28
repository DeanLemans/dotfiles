#!/bin/sh
# checks: guix/newer-versions.sh guix/server
# real versions of guix/server, fake git
oneTimeSetUp() {
	mkdir "$SHUNIT_TMPDIR/bin"
	cat > "$SHUNIT_TMPDIR/bin/git" << 'GIT'
#!/bin/sh
for repo; do :; done
case $repo in
	*/navidrome) printf 'abc\trefs/tags/%s\n' v0.9.0 v999.0.1 v999.1.0-beta ;;
	*/arti.git) printf 'abc\trefs/tags/%s\n' arti-v999.2.0 tor-dirmgr-v1000.0.0 ;;
	*/lokinet) exit 128 ;;
	*) printf 'abc\trefs/tags/%s\n' v0.0.1 0.0.1 lychee-v0.0.1 ;;
esac
GIT
	chmod +x "$SHUNIT_TMPDIR/bin/git"
	PATH=$SHUNIT_TMPDIR/bin:$PATH sh guix/newer-versions.sh > "$SHUNIT_TMPDIR/output" 2> "$SHUNIT_TMPDIR/errors"
	result=$?
}

testOnlyRealReleasesOfTheProgram() {
	assertContains "$(cat "$SHUNIT_TMPDIR/output")" "> 999.0.1, https://github.com/navidrome/navidrome"
	assertContains "$(cat "$SHUNIT_TMPDIR/output")" "> 999.2.0, https://gitlab.torproject.org"
}

# rest still gets checked. 1 line ∴ every other name was found in guix/server
testRepoThatDoesntAnswer() {
	assertEquals 1 "$result"
	assertEquals 1 "$(wc -l < "$SHUNIT_TMPDIR/errors" | tr -d ' ')"
	assertContains "$(cat "$SHUNIT_TMPDIR/errors")" "newer-versions: lokinet:"
}

# new binary has to be added there
testKnowsEveryBinary() {
	missing=$(sed -n 's/.*(release-binary "\([^"]*\)".*/\1/p' guix/server/binaries.scm | grep -vx pele | while read -r name; do
		grep -q "^$name http" guix/newer-versions.sh || echo "$name"
	done)
	assertEquals "" "$missing"
}

. shunit2
