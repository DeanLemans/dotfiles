#!/bin/sh
# checks: home/dot_local/bin/executable_server-backup-fetch.tmpl
# rsync = copies from a local folder instead of the server, ssh = runs it here w/ other home, age = fails on files w/ rotten in them
oneTimeSetUp() {
	bin=$SHUNIT_TMPDIR/bin
	remote=$SHUNIT_TMPDIR/remote
	server_home=$SHUNIT_TMPDIR/server_home
	recorded=$server_home/.local/state/server-backup-fetched
	mkdir "$bin"
	cat > "$bin/rsync" << RSYNC
#!/bin/sh
if [ "\$1" = --list-only ]; then
	ls "$remote" | sed 's/^/-rw-r--r--  1 2026-12-24 04:30:00 /'
	exit
fi
half=.
while [ \$# -gt 2 ]; do
	case \$1 in --partial-dir=*) half=\${1#*=} ;; esac
	shift
done
case \$1 in *"\${BREAK:-nothing}"*)
	mkdir -p "\$2/\$half"
	echo half > "\$2/\$half/\${1##*/}"
	exit 30
	;;
esac
cp "$remote/\${1##*/}" "\$2"
RSYNC
	cat > "$bin/ssh" << SSH
#!/bin/sh
case \$1 in *[][]*) exit 255 ;; esac
[ "\${BREAK:-}" != ssh ] || exit 255
HOME="$server_home" sh -c "\$2"
SSH
	cat > "$bin/age" << 'AGE'
#!/bin/sh
[ "$1 $2 $3" = "-d -i $HOME/.config/age/backup.key" ] || exit 1
! grep -q rotten "$4" && tar -cf - -C / dev/null 2> /dev/null
AGE
	printf '#!/bin/sh\ncat\n' > "$bin/zstd"
	printf '#!/bin/sh\ncat > /dev/null\n[ "$*" = "receive --dump" ]\n' > "$bin/btrfs"
	chmod +x "$bin"/*
	home=$SHUNIT_TMPDIR/home
	mkdir -p "$home/.config/age"
	touch "$home/.config/age/backup.key"
	chezmoi --source "$PWD" execute-template < home/dot_local/bin/executable_server-backup-fetch.tmpl > "$SHUNIT_TMPDIR/fetch"
}

setUp() {
	out="$SHUNIT_TMPDIR/out dir"
	rm -rf "$remote" "$out" "$server_home"
	mkdir "$remote" "$out" "$server_home"
	touch "$remote/last-success"
	for day in 22 23 24; do backup "$remote" "$day"; done
}

backup() { # folder day
	touch "$1/home-2026-12-$2.btrfs.zst.age" "$1/world-2026-12-$2.btrfs.zst.age" "$1/system-2026-12-$2.tar.zst.age"
}

fetch() {
	HOME=$home PATH=$bin:$PATH sh "$SHUNIT_TMPDIR/fetch" "$out" 2>&1
}

days() { # kind
	ls "$out" | sed -n "s/^$1-2026-12-\([0-9]*\)\..*/\1/p" | tr '\n' ' '
}

testOnlyNewest() {
	fetch > /dev/null
	assertEquals 0 $?
	assertEquals "24 " "$(days home)"
	assertEquals 3 "$(ls "$out" | wc -l)"
	assertTrue "server doesnt know" "[ -f '$recorded' ]"
}

testKeepsTwo() {
	backup "$out" 10
	backup "$out" 11
	fetch > /dev/null
	for kind in home world system; do assertEquals "$kind" "11 24 " "$(days "$kind")"; done
}

testFailedKeepsOld() {
	backup "$out" 10
	backup "$out" 11
	export BREAK=system
	fetch > /dev/null
	assertNotEquals 0 $?
	unset BREAK
	assertEquals "10 11 24 " "$(days home)"
	assertFalse "server thinks it worked" "[ -e '$recorded' ]"
}

testServerCantBeTold() {
	backup "$out" 10
	backup "$out" 11
	export BREAK=ssh
	output=$(fetch)
	assertNotEquals 0 $?
	unset BREAK
	assertContains "$output" "server doesnt know"
	assertEquals "11 24 " "$(days home)"
}

# next night server has a newer one ∴ half one never gets finished
testHalfDoesntCount() {
	backup "$out" 23
	export BREAK=home
	fetch > /dev/null
	unset BREAK
	backup "$remote" 25
	fetch > /dev/null
	assertEquals "23 25 " "$(days home)"
	assertEquals "half one is gone" "" "$(find "$out" -type f -size +0)"
}

# old ones are all i have then
testRottenKeepsOld() {
	for kind in home-2026-12-24.btrfs.zst.age system-2026-12-24.tar.zst.age; do
		rm -rf "$out"
		mkdir "$out"
		backup "$out" 10
		backup "$out" 11
		echo rotten > "$remote/$kind"
		output=$(fetch)
		assertNotEquals 0 $?
		assertContains "$output" "$kind doesnt unpack"
		assertEquals "10 11 24 " "$(days home)"
		assertFalse "server thinks it worked" "[ -e '$recorded' ]"
		: > "$remote/$kind"
	done
}

testNoKey() {
	mv "$home/.config/age/backup.key" "$home/key"
	assertContains "$(fetch)" "backup.key, cant test"
	assertEquals "downloads nothing" 0 "$(ls "$out" | wc -l)"
	mv "$home/key" "$home/.config/age/backup.key"
}

testMissingKind() {
	rm "$remote"/world-*
	assertContains "$(fetch)" "no world backup"
	assertEquals 0 "$(ls "$out" | wc -l)"
	assertFalse "server thinks it worked" "[ -e '$recorded' ]"
}

. shunit2
