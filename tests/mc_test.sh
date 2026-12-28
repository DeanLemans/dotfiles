#!/bin/sh
# checks: home/dot_local/bin/executable_mc guix/server/minecraft/files/world/datapacks/server/data/welcome/function/pork.mcfunction
# log lines as purpur 26.3 writes them
oneTimeSetUp() {
	PURPUR_DIR=$SHUNIT_TMPDIR
	mkdir "$PURPUR_DIR/logs"
	# only function, rest of mc wants server
	sed -n '/^players_online() {$/,/^}$/p' home/dot_local/bin/executable_mc > "$SHUNIT_TMPDIR/players_online.sh"
	[ -s "$SHUNIT_TMPDIR/players_online.sh" ] || fail "no players_online in mc"
	. "$SHUNIT_TMPDIR/players_online.sh"
}

online() { # log lines
	printf '%s\n' "$@" > "$PURPUR_DIR/logs/latest.log"
	players_online
}

server='[15:06:46] [Server thread/INFO]:'
chat='[15:07:00] [Async Chat Thread - #1/INFO]: [Not Secure] Eve:'

testCount() {
	assertEquals 0 "$(online "$server Done (12.3s)! For help, type \"help\"")"
	assertEquals 2 "$(online \
		"$server [vane-admin] [broadcast] Alice has joined the server" \
		"$server Alice[/192.0.2.1:33284] logged in with entity id 354454 at ([minecraft:overworld]608.5, 70.0, 233.5)" \
		"$server .Bedrock_1[/10.0.0.2:1] logged in with entity id 2 at ([minecraft:overworld]0.0, 64.0, 0.0)" \
		"$server Bob[/192.0.2.2:39994] logged in with entity id 372944 at ([minecraft:overworld]67.5, 80.8, -26.7)" \
		"$server Bob lost connection: Disconnected" \
		"$server [vane-admin] [broadcast] Bob has left the server")"
}

# never got in/chat that looks like login = 0
testOnlyRealLogins() {
	assertEquals 0 "$(online \
		"$server /10.0.0.3:2 lost connection: Disconnected" \
		"$server Eve (/10.0.0.3:2) lost connection: Disconnected" \
		"$chat Dean[/1.2.3.4:5] logged in with entity id 1 at (0, 0, 0)" \
		"$chat $server Dean[/1.2.3.4:5] logged in with entity id 1 at (0, 0, 0)")"
}

# 1 player before midnight, 1 after, older run doesnt count. -10 is newer than -9
testMidnight() {
	logs=$PURPUR_DIR/logs
	start='[17:56:29] [ServerMain/INFO]: [bootstrap] Running Java 25 (OpenJDK)'
	echo "$server Old[/10.0.0.4:1] logged in with entity id 1 at (0, 0, 0)" | gzip > "$logs/2026-12-22-9.log.gz"
	printf '%s\n' "$start" "$server Dean[/10.0.0.3:1] logged in with entity id 1 at (0, 0, 0)" |
		gzip > "$logs/2026-12-22-10.log.gz"
	echo "$server Eve[/10.0.0.3:2] logged in with entity id 2 at (0, 0, 0)" | gzip > "$logs/2026-12-23-1.log.gz"
	assertEquals 2 "$(online "$server Done")"
	assertEquals 1 "$(online "$server Dean lost connection: Disconnected")"
	assertEquals 0 "$(online "$start")"
	rm "$logs"/*.gz
}

mc() { # command, state of servers: what it asks herd
	mkdir -p "$SHUNIT_TMPDIR/bin"
	printf '#!/bin/sh\ncat "$PURPUR_DIR/.console"\necho sleep "$@"\n' > "$SHUNIT_TMPDIR/bin/sleep"
	printf '#!/bin/sh\necho minecraft\n' > "$SHUNIT_TMPDIR/bin/id"
	printf '#!/bin/sh\nshift 2\n[ "$1" != status ] || { echo "%s"; exit; }\necho "$@"\n' "${2:-}" > "$SHUNIT_TMPDIR/bin/herd"
	chmod +x "$SHUNIT_TMPDIR"/bin/*
	sed '/^\. \/etc\/minecraft\/env$/d' home/dot_local/bin/executable_mc > "$SHUNIT_TMPDIR/mc"
	HOME=$SHUNIT_TMPDIR PURPUR_DIR=$PURPUR_DIR MC_SHEPHERD_SOCKET=socket PATH=$SHUNIT_TMPDIR/bin:$PATH sh "$SHUNIT_TMPDIR/mc" "$1"
}

# backup.sh only copies world w/o save-off when purpur really is off
testNoAnswerIsntStopped() {
	mc state > /dev/null 2>&1 # makes the stubs
	printf '#!/bin/sh\nexit 1\n' > "$SHUNIT_TMPDIR/bin/herd"
	state() { # socket
		HOME=$SHUNIT_TMPDIR PURPUR_DIR=$PURPUR_DIR MC_SHEPHERD_SOCKET=$1 PATH=$SHUNIT_TMPDIR/bin:$PATH sh "$SHUNIT_TMPDIR/mc" state purpur
	}
	assertEquals stopped "$(state "$SHUNIT_TMPDIR/nothing")"
	guile -c '(bind (socket PF_UNIX SOCK_STREAM 0) AF_UNIX (cadr (command-line)))' "$SHUNIT_TMPDIR/dead"
	assertEquals unknown "$(state "$SHUNIT_TMPDIR/dead")"
}

testStartAndStop() {
	assertEquals "start velocity" "$(mc start)"
	assertEquals "$(printf 'stop purpur\nstart velocity')" "$(mc restart)"
	assertEquals "stop purpur" "$(mc stop)"
}

testPlayersAreWarned() {
	: > "$PURPUR_DIR/.console"
	online "$server Done" > /dev/null
	assertEquals "nobody online" "stop purpur" "$(mc stop "It is running")"
	assertEquals "" "$(cat "$PURPUR_DIR/.console")"
	online "$server Dean[/10.0.0.3:1] logged in with entity id 1 at (0, 0, 0)" > /dev/null
	assertContains "$(mc stop "It is running" | paste -s -)" "sleep 10	stop purpur"
	assertEquals "say server stops in 10 seconds" "$(cat "$PURPUR_DIR/.console")"
	restart=$(mc restart "It is running" | paste -s -)
	assertContains "$restart" "say DE DEANSTE DEAN IS RESTARTING THE FUCKING SERVER"
	assertContains "$restart" "sleep 20	function welcome:pork	sleep 1	"
	assertContains "$restart" "sleep 1	stop purpur	start velocity"
	assertEquals 10 "$(printf '%s\n' "$restart" | grep -o "function welcome:pork" | wc -l)"
	assertTrue "no such function" "[ -f guix/server/minecraft/files/world/datapacks/server/data/welcome/function/pork.mcfunction ]"
}

. shunit2
