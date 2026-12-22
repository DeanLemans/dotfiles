#!/bin/sh
# home/dot_local/bin/executable_mc: players online, from the server log (lines as purpur 26.3 writes them),
# start + restart also load the new mc-watch.sh
oneTimeSetUp() {
	PURPUR_DIR=$SHUNIT_TMPDIR
	mkdir "$PURPUR_DIR/logs"
	# only the function: the rest of mc wants the server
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
		"$server [vane-admin] [broadcast] valrius has joined the server" \
		"$server valrius[/84.105.129.47:33284] logged in with entity id 354454 at ([minecraft:overworld]608.5, 70.0, 233.5)" \
		"$server .Bedrock_1[/10.0.0.2:1] logged in with entity id 2 at ([minecraft:overworld]0.0, 64.0, 0.0)" \
		"$server SteadyBeetle[/178.230.85.220:39994] logged in with entity id 372944 at ([minecraft:overworld]67.5, 80.8, -26.7)" \
		"$server SteadyBeetle lost connection: Disconnected" \
		"$server [vane-admin] [broadcast] SteadyBeetle has left the server")"
}

# a connection that never got in + chat that looks like a login count nothing
testOnlyRealLogins() {
	assertEquals 0 "$(online \
		"$server /10.0.0.3:2 lost connection: Disconnected" \
		"$server Eve (/10.0.0.3:2) lost connection: Disconnected" \
		"$chat Dean[/1.2.3.4:5] logged in with entity id 1 at (0, 0, 0)" \
		"$chat $server Dean[/1.2.3.4:5] logged in with entity id 1 at (0, 0, 0)")"
}

mc() { # command: what it asks herd
	mkdir -p "$SHUNIT_TMPDIR/bin"
	printf '#!/bin/sh\necho minecraft\n' > "$SHUNIT_TMPDIR/bin/id"
	printf '#!/bin/sh\nshift 2\necho "$@"\n' > "$SHUNIT_TMPDIR/bin/herd"
	chmod +x "$SHUNIT_TMPDIR/bin/id" "$SHUNIT_TMPDIR/bin/herd"
	sed '/^\. \/etc\/minecraft\/env$/d' home/dot_local/bin/executable_mc > "$SHUNIT_TMPDIR/mc"
	HOME=$SHUNIT_TMPDIR MC_SHEPHERD_SOCKET=socket PATH=$SHUNIT_TMPDIR/bin:$PATH sh "$SHUNIT_TMPDIR/mc" "$1"
}

testStartLoadsNewWatch() {
	assertEquals "$(printf 'start velocity\nrestart mc-watch')" "$(mc start)"
	assertEquals "$(printf 'stop purpur\nstart velocity\nrestart mc-watch')" "$(mc restart)"
	assertEquals "stop purpur" "$(mc stop)"
}

. shunit2
