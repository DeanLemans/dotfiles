#!/bin/sh
# checks: guix/server/monitoring/watchdog.sh
# fake /sys/class/watchdog, watchdogd only prints which device it got
oneTimeSetUp() {
	mkdir "$SHUNIT_TMPDIR/bin" "$SHUNIT_TMPDIR/sys" "$SHUNIT_TMPDIR/sys/watchdog0" "$SHUNIT_TMPDIR/sys/watchdog1"
	echo mei_wdt > "$SHUNIT_TMPDIR/sys/watchdog0/identity"
	echo iTCO_wdt > "$SHUNIT_TMPDIR/sys/watchdog1/identity"
	# shellcheck disable=SC2016 # fake one fills it in
	printf '#!/bin/sh\nfor last; do :; done\necho "$last"\n' > "$SHUNIT_TMPDIR/bin/watchdogd"
	chmod +x "$SHUNIT_TMPDIR/bin/watchdogd"
	sed "s|/sys/class/watchdog|$SHUNIT_TMPDIR/sys|" guix/server/monitoring/watchdog.sh > "$SHUNIT_TMPDIR/watchdog"
}

watchdog() { PATH=$SHUNIT_TMPDIR/bin:$PATH sh "$SHUNIT_TMPDIR/watchdog" "$1" 2>&1; }

testFindsDeviceByName() {
	assertEquals /dev/watchdog1 "$(watchdog iTCO_wdt)"
}

testUnknownChipFails() {
	output=$(watchdog other_wdt)
	assertEquals 1 $?
	assertContains "$output" "no other_wdt"
}

. shunit2
