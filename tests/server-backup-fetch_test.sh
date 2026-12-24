#!/bin/sh
# rsync = copies from a local folder instead of the server
oneTimeSetUp() {
	bin=$SHUNIT_TMPDIR/bin
	remote=$SHUNIT_TMPDIR/remote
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
	chmod +x "$bin/rsync"
	chezmoi --source "$PWD" execute-template < home/dot_local/bin/executable_server-backup-fetch.tmpl > "$SHUNIT_TMPDIR/fetch"
}

setUp() {
	out="$SHUNIT_TMPDIR/out dir"
	rm -rf "$remote" "$out"
	mkdir "$remote" "$out"
	touch "$remote/last-success"
	for day in 22 23 24; do backup "$remote" "$day"; done
}

backup() { # folder day
	touch "$1/home-2026-12-$2.btrfs.zst.age" "$1/world-2026-12-$2.btrfs.zst.age" "$1/system-2026-12-$2.tar.zst.age"
}

fetch() {
	PATH=$bin:$PATH sh "$SHUNIT_TMPDIR/fetch" "$out" 2>&1
}

days() { # kind
	ls "$out" | sed -n "s/^$1-2026-12-\([0-9]*\)\..*/\1/p" | tr '\n' ' '
}

testOnlyNewest() {
	fetch > /dev/null
	assertEquals 0 $?
	assertEquals "24 " "$(days home)"
	assertEquals 3 "$(ls "$out" | wc -l)"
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

testMissingKind() {
	rm "$remote"/world-*
	assertContains "$(fetch)" "no world backup"
	assertEquals 0 "$(ls "$out" | wc -l)"
}

. shunit2
