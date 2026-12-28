#!/bin/sh
# checks: home/dot_local/bin/executable_server-watch.tmpl home/dot_local/lib/daemon-lock.sh
# real script, curl + notify-send + sleep are fake. each sleep = next line of $answers: server own-internet (1 = up)
oneTimeSetUp() {
	mkdir "$SHUNIT_TMPDIR/bin" "$SHUNIT_TMPDIR/home" "$SHUNIT_TMPDIR/home/.local" "$SHUNIT_TMPDIR/home/.local/lib"
	cp home/dot_local/lib/daemon-lock.sh "$SHUNIT_TMPDIR/home/.local/lib/"
	chezmoi --source "$PWD" execute-template < home/dot_local/bin/executable_server-watch.tmpl > "$SHUNIT_TMPDIR/server-watch"
	cat > "$SHUNIT_TMPDIR/bin/curl" << 'CURL'
#!/bin/sh
read -r server internet < "$TEST_DIR/now"
for url; do :; done
case $url in
	https://*) [ "$internet" = 1 ] ;;
	*) [ "$server" = 1 ] ;;
esac
CURL
	cat > "$SHUNIT_TMPDIR/bin/notify-send" << 'NOTIFY'
#!/bin/sh
case $* in
	*"is down"*) echo down ;;
	*"is back"*) echo back ;;
esac >> "$TEST_DIR/notified"
NOTIFY
	# lock also sleeps, 1 second
	cat > "$SHUNIT_TMPDIR/bin/sleep" << 'SLEEP'
#!/bin/sh
[ "$1" = 300 ] || exit 0
sed 1d "$TEST_DIR/answers" > "$TEST_DIR/rest"
mv "$TEST_DIR/rest" "$TEST_DIR/answers"
head -n 1 "$TEST_DIR/answers" > "$TEST_DIR/now"
[ -s "$TEST_DIR/now" ] || kill "$PPID"
SLEEP
	chmod +x "$SHUNIT_TMPDIR/bin/"*
}

watch() { # answers > what got notified
	printf '%s\n' "$@" > "$SHUNIT_TMPDIR/answers"
	printf '%s\n' "$1" > "$SHUNIT_TMPDIR/now"
	: > "$SHUNIT_TMPDIR/notified"
	TEST_DIR=$SHUNIT_TMPDIR HOME=$SHUNIT_TMPDIR/home PATH=$SHUNIT_TMPDIR/bin:$PATH \
		timeout 20 sh "$SHUNIT_TMPDIR/server-watch"
	tr '\n' ' ' < "$SHUNIT_TMPDIR/notified"
}

test_up_or_short_restart_is_quiet() {
	assertEquals "" "$(watch "1 1" "0 1" "0 1" "1 1")"
}

test_down_notifies_once_then_back() {
	assertEquals "down back " "$(watch "0 1" "0 1" "0 1" "0 1" "0 1" "1 1" "1 1")"
}

test_own_internet_down_doesnt_count() {
	assertEquals "" "$(watch "0 0" "0 0" "0 0" "0 0" "1 1")"
}

. shunit2
