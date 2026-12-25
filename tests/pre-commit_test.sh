#!/bin/sh
# git sets GIT_DIR ETC in hooks ∴ w/o unset this commits in real repo
for variable in $(git rev-parse --local-env-vars); do unset "$variable"; done

setUp() {
	repo=$SHUNIT_TMPDIR/repo
	rm -rf "$repo"
	git init -q "$repo"
	mkdir -p "$repo/guix/server" "$repo/site"
	printf '#!/bin/sh\necho checked\n' > "$repo/guix/check.sh"
	chmod +x "$repo/guix/check.sh"
}

hook() { # files to stage
	git -C "$repo" add "$@"
	(cd "$repo" && sh "$hook_file" 2>&1)
}
hook_file=$PWD/.githooks/pre-commit

testDatapackFileIsChecked() {
	echo '{}' > "$repo/guix/server/pack.json"
	assertEquals checked "$(hook guix/server/pack.json)"
}

testSiteFileIsChecked() {
	echo '{ print }' > "$repo/site/page.awk"
	assertEquals checked "$(hook site/page.awk)"
}

testForgottenFileFails() {
	echo '{}' > "$repo/guix/server/pack.json"
	echo '{}' > "$repo/guix/server/forgotten.json"
	output=$(hook guix/server/pack.json)
	assertFalse "commit w/o forgotten.json allowed" $?
	assertContains "$output" guix/server/forgotten.json
	assertNotContains "$output" pack.json
}

# commit of smth else may leave them
testOtherCommitsPass() {
	echo '{}' > "$repo/guix/server/forgotten.json"
	echo hi > "$repo/notes.md"
	assertEquals "" "$(hook notes.md)"
}

. shunit2
