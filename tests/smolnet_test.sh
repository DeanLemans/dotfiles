#!/bin/sh
# checks: guix/server/site/smolnet.sh
# requests come from anyone ∴ nothing outside site gets served
oneTimeSetUp() {
	site=$SHUNIT_TMPDIR/site
	mkdir -p "$site/notes"
	echo "front page" > "$site/index.gmi"
	echo "a note" > "$site/notes/a.gmi"
	echo "bytes" > "$site/a.png"
	echo "secret" > "$SHUNIT_TMPDIR/secret"
	# copy w/ test site ≠ server paths
	sed -e '/^PATH=/d' -e "s|^root=.*|root=$site|" guix/server/site/smolnet.sh > "$SHUNIT_TMPDIR/smolnet.sh"
	grep -qx "root=$site" "$SHUNIT_TMPDIR/smolnet.sh" || fail "no root= line in smolnet.sh"
}

request() { # protocol line
	printf '%s\r\n' "$2" | sh "$SHUNIT_TMPDIR/smolnet.sh" "$1"
}

testPages() {
	assertEquals "front page" "$(request nex /)"
	assertEquals "a note" "$(request nex /notes/a.gmi)"
	assertEquals "a note" "$(request nex '/notes/a.gmi?query')"
}

testNothingOutsideTheSite() {
	for path in ../secret /../secret /notes/../../secret '/%2e%2e/secret' /Index.gmi '/a b' /notes; do
		assertEquals "$path" "not found" "$(request nex "$path")"
	done
}

# every other finger query = front page
testFinger() {
	assertEquals "front page" "$(request finger '')"
	assertEquals "front page" "$(request finger dean)"
	# no snapshot in test ∴ fallback line
	assertContains "$(request finger status)" "no status yet"
	assertContains "$(request finger '/W status')" "no status yet"
}

testStatusPage() {
	response=$(printf 'GET / HTTP/1.1\r\nHost: x\r\n\r\n' | sh "$SHUNIT_TMPDIR/smolnet.sh" status)
	assertContains "$response" "HTTP/1.0 200 OK"
	assertContains "$response" "no status yet"
}

testSpartan() {
	assertContains "$(request spartan 'host /notes/a.gmi 0')" "a note"
	assertContains "$(request spartan 'host /../secret 0')" "4 not found"
}

testGemini() {
	assertEquals "$(printf '20 text/gemini\r\nfront page')" "$(request gemini gemini://host)"
	assertEquals "$(printf '20 image/png\r\nbytes')" "$(request gemini 'gemini://[200::1]:1965/a.png')"
	assertContains "$(request gemini gemini://host/../secret)" "51 "
	assertContains "$(request gemini https://host/)" "59 "
}

testUrlProtocols() {
	assertContains "$(request text text://host/notes/a.gmi)" "a note"
	assertContains "$(request scorpion 'R scorpion://host/notes/a.gmi')" "a note"
	assertContains "$(request scorpion 'S scorpion://host/')" "59 "
	assertContains "$(request scroll 'scroll://host/notes/a.gmi en')" "a note"
	assertContains "$(request scroll 'http://host/ en')" "59 "
	assertContains "$(request molerat 'get host/notes/a.gmi')" "a note"
	assertContains "$(request molerat 'put host/')" "read only"
}

. shunit2
