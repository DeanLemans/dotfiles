#!/bin/sh
# checks: guix/server/backup/git-mirror.sh
# real git, fake github = folder
# git sets GIT_INDEX_FILE ETC in hooks ∴ w/o unset this commits in real repo
for variable in $(git rev-parse --local-env-vars); do unset "$variable"; done
oneTimeSetUp() {
	export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
	mkdir "$SHUNIT_TMPDIR/bin"
	printf '#!/bin/sh\nshift\nexec "$@"\n' > "$SHUNIT_TMPDIR/bin/s6-setuidgid"
	chmod +x "$SHUNIT_TMPDIR/bin/s6-setuidgid"
	PATH=$SHUNIT_TMPDIR/bin:$PATH
	github=$SHUNIT_TMPDIR/github/dotfiles.git
	copies=$SHUNIT_TMPDIR/copies
}

setUp() {
	rm -rf "$SHUNIT_TMPDIR/github" "$copies"
	mkdir "$SHUNIT_TMPDIR/github" "$copies"
	git init -q -b main "$github"
	commit first
}

commit() { # message [option]
	git -C "$github" -c user.name=a -c user.email=a commit -q --allow-empty -m "$@"
}
mirror() { sh guix/server/backup/git-mirror.sh "$copies" "$@" 2>&1; }
newest() { git -C "$copies/dotfiles" log -1 --format=%s main; }

testClonesThenFollows() {
	mirror "$github"
	assertEquals first "$(newest)"
	commit second
	mirror "$github"
	assertEquals second "$(newest)"
}

testKeepsDeletedBranch() {
	git -C "$github" branch old
	mirror "$github"
	git -C "$github" branch -q -D old
	mirror "$github"
	assertTrue "git -C '$copies/dotfiles' rev-parse -q --verify old"
}

testKeepsOverwrittenCommit() {
	mirror "$github"
	lost=$(git -C "$github" rev-parse main)
	commit rewritten --amend
	mirror "$github"
	assertEquals rewritten "$(newest)"
	git -C "$copies/dotfiles" gc -q --prune=now
	assertTrue "git -C '$copies/dotfiles' cat-file -e $lost"
}

# 1 gone repo ≠ no copy of the others, but i hear about it
testBrokenOneDoesntStopOthers() {
	answer=$(mirror "$SHUNIT_TMPDIR/github/gone.git" "$github")
	assertFalse "$?"
	assertContains "$answer" "git-mirror: failed: $SHUNIT_TMPDIR/github/gone.git"
	assertEquals first "$(newest)"
}

. shunit2
