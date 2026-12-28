#!/bin/sh
# checks: home/dot_local/lib/daemon-lock.sh
# real daemons, sleep = their work
oneTimeSetUp() {
	lib=$PWD/home/dot_local/lib/daemon-lock.sh
	daemon=$SHUNIT_TMPDIR/test-daemon
	cat > "$daemon" << DAEMON
#!/bin/sh
. "$lib"
daemon_lock test-daemon || exit 0
echo "\$\$" >> "$SHUNIT_TMPDIR/running"
trap 'kill \$child 2> /dev/null; exit 0' TERM
sleep 30 > /dev/null 2>&1 &
child=\$!
wait "\$child"
DAEMON
}

setUp() {
	export HOME="$SHUNIT_TMPDIR/home"
	rm -rf "$HOME" "$SHUNIT_TMPDIR/running"
	mkdir "$HOME"
	touch "$SHUNIT_TMPDIR/running"
	unset XDG_RUNTIME_DIR XDG_CACHE_HOME
}

tearDown() {
	while read -r pid; do kill "$pid" 2> /dev/null; done < "$SHUNIT_TMPDIR/running"
	wait
}

running() { wc -l < "$SHUNIT_TMPDIR/running" | tr -d ' '; }

# busy machine starts slower ∴ no fixed sleep
wait_for() { # count: started since setUp
	tries=0
	while [ "$(running)" -lt "$1" ] && [ "$tries" -lt 100 ]; do
		sleep 0.1
		tries=$((tries + 1))
	done
}

test_many_at_once_is_one() {
	for _ in 1 2 3 4 5 6 7 8; do sh "$daemon" & done
	wait_for 1
	sleep 1
	assertEquals 1 "$(running)"
}

# login shell has XDG_RUNTIME_DIR, claude hook doesnt
test_other_environment_is_same_lock() {
	mkdir "$HOME/run"
	XDG_RUNTIME_DIR=$HOME/run sh "$daemon" &
	wait_for 1
	sh "$daemon" &
	sleep 1.5
	assertEquals 1 "$(running)"
}

test_starts_again_after_stop_or_crash() {
	count=0
	for signal in TERM KILL; do
		sh "$daemon" &
		count=$((count + 1))
		wait_for "$count"
		pid=$(tail -n 1 "$SHUNIT_TMPDIR/running")
		kill -s "$signal" "$pid"
		wait "$pid" 2> /dev/null
	done
	sh "$daemon" &
	wait_for 3
	assertEquals 3 "$(running)"
}

# after reboot old pid can be somebody else
test_pid_of_other_program_doesnt_count() {
	mkdir "$HOME/.cache"
	echo "$$" > "$HOME/.cache/test-daemon.pid"
	sh "$daemon" &
	wait_for 1
	assertEquals 1 "$(running)"
}

# same pid again after power off
test_own_old_pid_doesnt_count() {
	mkdir "$HOME/.cache"
	# shellcheck disable=SC2016 # inner sh fills it in
	sh -c 'echo "$$" > "$HOME/.cache/test-daemon.pid"; exec sh "$0"' "$daemon" &
	wait_for 1
	assertEquals 1 "$(running)"
}

test_stop_leaves_lock_of_other() {
	sh "$daemon" &
	wait_for 1
	echo 999999 > "$HOME/.cache/test-daemon.pid"
	pid=$(cat "$SHUNIT_TMPDIR/running")
	kill "$pid"
	wait "$pid" 2> /dev/null
	assertEquals 999999 "$(cat "$HOME/.cache/test-daemon.pid")"
}

. shunit2
