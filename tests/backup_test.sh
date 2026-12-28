#!/bin/sh
# checks: guix/server/backup/backup.sh
# ⚠ backup thats only half there has to say so, but 1 broken part doesnt cost the others
# btrbk, btrfs + age are fake, rest is real. fake age copies ≠ encrypts
oneTimeSetUp() {
	root=$SHUNIT_TMPDIR/root
	bin=$SHUNIT_TMPDIR/bin
	mkdir "$bin"
	# "$BROKEN" = what fails
	cat > "$bin/btrbk" << 'STUB'
#!/bin/sh
[ "$BROKEN" != "btrbk $4" ] || exit 10
STUB
	cat > "$bin/btrfs" << 'STUB'
#!/bin/sh
echo "$5" > "$4"
STUB
	cat > "$bin/age" << 'STUB'
#!/bin/sh
cat "$5" > "$4"
STUB
	chmod +x "$bin"/*
	# "Saved the game" lands in log like in purpur
	cat > "$SHUNIT_TMPDIR/mc" << STUB
echo "\$3 \$4" >> "$SHUNIT_TMPDIR/console"
case "\$BROKEN \$3" in
	"stopped save-off") echo "purpur isnt running" >&2; exit 1 ;;
	"noanswer save-off") echo "the minecraft shepherd doesnt answer" >&2; exit 1 ;;
	*" save-all") echo "[04:30:00] [Server thread/INFO]: System chat: Saved the game" >> "$root/srv/minecraft/purpur-server/logs/latest.log" ;;
esac
STUB
	sed "s|/home/|$root/home/|g; s|/srv/|$root/srv/|g; s|/var/backups|$root/var/backups|g; s|/var/lib/backup-work|$root/work|g
		s|/etc/minecraft/mc|$SHUNIT_TMPDIR/mc|; s|\"/\$path\"|\"$root/\$path\"|g; s|tar -C / |tar -C $root |" \
		guix/server/backup/backup.sh > "$SHUNIT_TMPDIR/backup.sh"
}

setUp() {
	rm -rf "$root" "$SHUNIT_TMPDIR/console"
	mkdir -p "$root/srv/minecraft/purpur-server/logs" "$root/home/.snapshots/home.20261224" "$root/srv/.snapshots/world.20261224" \
		"$root/etc/ssh" "$root/var/lib/i2pd" "$root/var/lib/smolnet-tls" "$root/var/lib/arti/state"
	echo key > "$root/etc/yggdrasil-private.conf"
	echo old > "$root/srv/minecraft/purpur-server/logs/latest.log"
	mkdir -p "$root/var/backups" "$root/work"
}

backup() { # what is broken
	BROKEN=$1 PATH=$bin:$PATH sh "$SHUNIT_TMPDIR/backup.sh" btrbk.conf recipient > "$SHUNIT_TMPDIR/out" 2>&1
}

saved() { # kinds that have a file
	(cd "$root/var/backups" && for file in *.age; do echo "${file%%-*}"; done | paste -s -d ' ' -)
}

testAllWorks() {
	backup '' || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals "home system world" "$(saved)"
	assertTrue "no last-success" "[ -e '$root/var/backups/last-success' ]"
	assertEquals "save-off save-all save-on" "$(cut -d' ' -f1 "$SHUNIT_TMPDIR/console" | paste -s -d ' ' -)"
}

testStoppedServerIsFine() {
	backup stopped || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals "home system world" "$(saved)"
}

testBrokenPartKeepsTheRest() {
	assertFalse "backup noanswer"
	assertEquals "home system" "$(saved)"
	assertContains "$(cat "$SHUNIT_TMPDIR/out")" "backup: failed: world"
	assertFalse "counts as success" "[ -e '$root/var/backups/last-success' ]"
}

testBrokenHome() {
	assertFalse "backup 'btrbk /home'"
	assertEquals "system world" "$(saved)"
}

testMissingKeys() {
	rm -r "$root/etc/ssh"
	assertFalse "backup ''"
	assertEquals "home system world" "$(saved)"
	assertContains "$(cat "$SHUNIT_TMPDIR/out")" "no /etc/ssh"
}

# minecraft user could swap its log for one that never ends
testFakeLogDoesntHang() {
	rm "$root/srv/minecraft/purpur-server/logs/latest.log"
	mkfifo "$root/srv/minecraft/purpur-server/logs/latest.log"
	assertFalse "backup ''"
	assertEquals "home system" "$(saved)"
	assertContains "saving stays off" "$(cat "$SHUNIT_TMPDIR/console")" save-on
}

testOldOnesGo() {
	for day in 01 02 03 04; do touch -d "2026-12-$day" "$root/var/backups/home-2026-12-$day.btrfs.zst.age"; done
	backup '' || fail "$(cat "$SHUNIT_TMPDIR/out")"
	assertEquals 3 "$(find "$root/var/backups" -name 'home-*' | wc -l)"
}

. shunit2
