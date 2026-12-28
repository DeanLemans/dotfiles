#!/bin/sh
# checks: home/dot_local/bin/executable_server-status home/dot_config/wtf/config.yml guix/server/monitoring/status-snapshot.sh
# monit answers w/ colors + box lines, services run it w/o locale
oneTimeSetUp() {
	bin=$SHUNIT_TMPDIR/bin
	log=$SHUNIT_TMPDIR/log
	backups=$SHUNIT_TMPDIR/backups
	home=$SHUNIT_TMPDIR/home
	copy=$home/.local/state/server-backup-fetched
	channels=$SHUNIT_TMPDIR/channels.scm
	history=$SHUNIT_TMPDIR/history
	purpur=$SHUNIT_TMPDIR/minecraft/purpur-server
	mkdir "$bin"
	# summary = all groups, summary-<group> = 1 more row in that one
	cat > "$bin/curl" << CURL
#!/bin/sh
cat "$SHUNIT_TMPDIR/summary"
for url in "\$@"; do :; done
case \$url in *group=*) cat "$SHUNIT_TMPDIR/summary-\${url##*=}" 2> /dev/null || : ;; esac
CURL
	cat > "$bin/vnstat" << 'VNSTAT'
#!/bin/sh
[ "$*" = --oneline ] || exit 1
echo "1;eth0;2026-12-25;1.20 GiB;3.40 GiB;4.60 GiB;1 Mbit/s;2026-12;30 GiB;60 GiB;90 GiB;1 Mbit/s;1 TiB;2 TiB;3 TiB"
VNSTAT
	chmod +x "$bin/curl" "$bin/vnstat"
	cat > "$SHUNIT_TMPDIR/mc" << 'MC'
printf 'minecraft 26.3, players online: 1\n  purpur      running\n  velocity    running\n\n'
printf 'purpur plugins\n  LuckPerms   5.5  ok\n\nupdates: 1 NEWER, 0 NOT CHECKED, 0 GONE, 2 to check by hand (on main pc: sh guix/server/minecraft/mc-files.sh update)\n'
MC
	echo "reachable at" > "$SHUNIT_TMPDIR/addresses"
	sed "s|^PATH=.*||; s|/var/log/server-|$log/|g; s|/var/backups|$backups|g; s|/etc/minecraft/mc|$SHUNIT_TMPDIR/mc|
		s|/run/server-status.txt|$SHUNIT_TMPDIR/snapshot|; s|/etc/server-addresses|$SHUNIT_TMPDIR/addresses|; s|/run/service-problems|$SHUNIT_TMPDIR/service-problems|; s|/run/trading-bot.txt|$SHUNIT_TMPDIR/trading-bot.txt|
		s|/srv/minecraft/|$SHUNIT_TMPDIR/minecraft/|; s|/var/lib/server-apply/repo/guix/channels.scm|$channels|
		s|/var/lib/server-history|$history|; s|/run/booted-system/kernel|$SHUNIT_TMPDIR/booted|; s|/run/current-system/kernel|$SHUNIT_TMPDIR/current|" \
		home/dot_local/bin/executable_server-status > "$SHUNIT_TMPDIR/server-status"
}

# all is fine
setUp() {
	rm -rf "$log" "$backups" "$home"
	mkdir -p "$log" "$backups" "${copy%/*}" "$SHUNIT_TMPDIR/minecraft"
	: > "$SHUNIT_TMPDIR/service-problems"
	rm -f "$SHUNIT_TMPDIR"/minecraft/.deploy-problems-* "$SHUNIT_TMPDIR/trading-bot.txt"
	touch "$backups/last-success" "$copy"
	for kind in home world system; do echo x > "$backups/$kind-2026-12-24.age"; done
	echo "ok 2026-12-24 00:15, abc" > "$log/apply.status"
	packages_from 3
	rm -f "$history" "$SHUNIT_TMPDIR"/summary-*
	rm -rf "$purpur"
	mkdir -p "$purpur/logs"
	echo '[00:00:01] [ServerMain/INFO]: [bootstrap] Running Java 25' > "$purpur/logs/latest.log"
	ln -sfn /same "$SHUNIT_TMPDIR/booted"
	ln -sfn /same "$SHUNIT_TMPDIR/current"
	row sshd OK > "$SHUNIT_TMPDIR/summary"
	server_status public > "$SHUNIT_TMPDIR/snapshot"
}

row() { # name status
	printf '\033[0;90m│\033[0m %-10s\033[0;90m│\033[0m \033[0;92m%-14s\033[0m\033[0;90m│\033[0m\n' "$1" "$2"
}

server_status() { # arguments
	HOME=$home LC_ALL=C PATH=$bin:$PATH sh "$SHUNIT_TMPDIR/server-status" "$@" 2>&1
}

days_ago() { # days file
	touch -d "@$(($(date +%s) - $1 * 86400 - 60))" "$2"
}

packages_from() { # days ago
	printf ';; https://example.org/eval/1\n;; %s\n' "$(date -d "@$(($(date +%s) - $1 * 86400 - 60))" '+%F %T')" > "$channels"
}

sample() { # hours ago, load, players, GiB used, GiB free, [memory %, temperature]
	echo "$(($(date +%s) - $1 * 3600 - 60)) $2 $3 $(($4 * 1048576)) $(($5 * 1048576))${6:+ $6 $7}" >> "$history"
}

testRowsStay() {
	{
		echo '┌────┬────┐'
		row sshd OK
		echo '└────┴────┘'
	} > "$SHUNIT_TMPDIR/summary"
	assertEquals "$(row sshd OK)" "$(server_status system)"
}

testProblems() {
	for status in OK 'Not monitored' Waiting Initializing; do row fine "$status"; done > "$SHUNIT_TMPDIR/summary"
	assertEquals "nothing broken" "" "$(server_status problems)"
	row purpur 'Connection failed' >> "$SHUNIT_TMPDIR/summary"
	echo "failed 2026-12-24 00:15, reconfigure" > "$log/apply.status"
	assertEquals "$(row purpur 'Connection failed')
apply: failed 2026-12-24 00:15, reconfigure" "$(server_status problems)"
}

# every timer reports ∴ new ones too
testJobsServicesConfigs() {
	echo "ok 2026-12-24 04:30" > "$log/backup.status"
	echo "failed since 2026-12-24 03:00, why as root: herd status guix-gc" > "$log/guix-gc.status"
	echo "service arti is off" > "$SHUNIT_TMPDIR/service-problems"
	echo "purpur: cant merge x.yml" > "$SHUNIT_TMPDIR/minecraft/.deploy-problems-purpur"
	assertEquals "guix-gc: failed since 2026-12-24 03:00, why as root: herd status guix-gc
service arti is off
purpur: cant merge x.yml" "$(server_status problems)"
	rm "$SHUNIT_TMPDIR/service-problems"
	assertContains "$(server_status problems)" "service-check never ran"
}

testMonitWithoutChecks() {
	echo "Monit 5.35.2 uptime: 1m" > "$SHUNIT_TMPDIR/summary"
	assertContains "$(server_status problems)" "monit answers w/o any checks"
}

testOldBackups() {
	days_ago 1 "$backups/last-success"
	days_ago 13 "$copy"
	assertEquals "still ok" "" "$(server_status problems)"
	days_ago 2 "$backups/last-success"
	days_ago 14 "$copy"
	problems=$(server_status problems)
	assertContains "$problems" "no server backup for 2 days, last: "
	assertContains "$problems" "2d ago. as root: herd trigger backup"
	assertContains "$problems" "14d ago. on main pc: server-backup-fetch"
}

# no time in it ∵ alert would mail every hour
testBotWaits() {
	run="  run       2026-12-26 18:07, "
	printf 'bitvavo   no decision yet\n%sbought\n' "$run" > "$SHUNIT_TMPDIR/trading-bot.txt"
	assertEquals "" "$(server_status problems)"
	printf 'bitvavo   no decision yet\n%swaiting: no budget yet for bitvavo-paper, see bot.py\n' "$run" > "$SHUNIT_TMPDIR/trading-bot.txt"
	assertEquals "trading-bot waiting: no budget yet for bitvavo-paper, see bot.py" "$(server_status problems)"
	assertContains "$(server_status)" "BROKEN: 1"
	assertNotContains "$(server_status public)" "trading-bot"
}

testNoBackupsYet() {
	rm "$backups"/* "$copy"
	problems=$(server_status problems)
	assertContains "$problems" "no server backup for 2 days, last: NEVER"
	assertContains "$problems" "no copy on main pc for 14 days, last: NEVER"
	assertContains "$(server_status)" "sizes     home NONE, world NONE, system NONE"
}

testDashboard() {
	page=$(server_status)
	assertEquals "nothing broken, 1 checks ok" "$(printf '%s\n' "$page" | head -n 1)"
	assertContains "$page" "main pc   copied + tested 2"
	assertContains "$page" "0h ago"
	assertContains "$page" "config    ok 2026-12-24 00:15, abc"
	assertContains "$page" "3d ago"
	assertContains "$page" "traffic   today 1.20 GiB in, 3.40 GiB out, month 90 GiB"
	assertContains "$page" "  purpur    running"
	assertContains "$page" "version   26.3, players online: 1"
	assertContains "$page" "updates   1 NEWER"
	for name in up load memory disk; do assertContains "$page" "  $name "; done
	assertNotContains "colors in pipe" "$page" "$(printf '\033')[3"
	assertNotContains "too long" "$page" LuckPerms
	days_ago 20 "$copy"
	assertEquals "BROKEN: 1" "$(server_status | head -n 1)"
}

testChecksCounted() {
	for status in OK OK 'Not monitored' Waiting; do row fine "$status"; done > "$SHUNIT_TMPDIR/summary"
	assertEquals "nothing broken, 2 checks ok" "$(server_status | head -n 1)"
	assertEquals "nothing broken, 2 checks ok" "$(server_status public | head -n 1)"
}

testOldPackages() {
	packages_from 29
	assertEquals "still ok" "" "$(server_status problems)"
	packages_from 30
	assertContains "$(server_status problems)" "guix packages older than 30 days, from 2"
	assertNotContains "tells everyone" "$(server_status public)" "older than 30"
}

testDiskGrowth() {
	assertContains "$(server_status)" "growth    not known yet"
	sample 200 0 0 1 900 # over 7 days old, doesnt count
	sample 144 0 0 100 200
	sample 24 0 0 105 195
	assertContains "$(server_status)" "growth    +5.0 GiB in 5 days, full in ~195 days"
	assertEquals "far away" "" "$(server_status problems)"
	sample 0 0 0 220 80
	assertContains "$(server_status)" "growth    +120.0 GiB in 6 days, full in ~4 days"
	assertContains "$(server_status problems)" "disk full in under 14 days"
	sample 0 0 0 90 210
	assertContains "shrinks" "$(server_status)" "growth    -10.0 GiB in 6 days"
	assertEquals "shrinks" "" "$(server_status problems)"
}

testBars() {
	assertContains "nothing yet" "$(server_status)" "last 24h"
	sample 30 99 99 1 1 # yesterday
	sample 23 2 0 1 1
	sample 1 4.5 3 1 1
	sample 0 1 1 1 1
	page=$(TERM=linux server_status)
	assertContains "$page" "  load      =                     #-  max 4.5"
	assertContains "$page" "  players   _                     #-  max 3"
	assertContains "$(TERM=xterm-kitty server_status)" "█▃  max 3"
	assertContains "lines from before memory + temp" "$page" "memory %  not measured yet"
	sample 0 1 1 1 1 80 66
	page=$(server_status)
	assertContains "$page" "  max 80"
	assertContains "$page" "  max 66"
}

testOldBackupIsColored() {
	assertContains "$(WTF_WIDGET_WIDTH=0 server_status part backups)" "server    $(printf '\033[32m')"
	days_ago 1 "$backups/last-success"
	assertContains "$(WTF_WIDGET_WIDTH=0 server_status part backups)" "server    $(printf '\033[33m')"
	days_ago 2 "$backups/last-success"
	assertContains "$(WTF_WIDGET_WIDTH=0 server_status part backups)" "server    $(printf '\033[31m')"
}

# chat cant fake lines ∵ whole start has to match
testMinecraftLog() {
	{
		echo '[23:00:00] [Server thread/INFO]: stale[/1.2.3.4:5] logged in with entity id 1 at (0, 0, 0)'
	} | gzip > "$purpur/logs/2026-12-24-1.log.gz"
	assertContains "restart = everyone is gone" "$(server_status part minecraft)" "online    nobody"
	cat > "$purpur/logs/latest.log" << 'LOG'
[00:01:00] [Server thread/INFO]: alice[/1.2.3.4:5] logged in with entity id 1 at (0, 0, 0)
[00:02:00] [Server thread/INFO]: .bob[/1.2.3.4:5] logged in with entity id 2 at (0, 0, 0)
[00:03:00] [Async Chat Thread - #1/INFO]: <alice> .bob lost connection: lol
[00:04:00] [Server thread/INFO]: alice lost connection: Disconnected
[00:05:00] [Server thread/WARN]: Can't keep up! Is the server overloaded? Running 2500ms or 50 ticks behind
[00:06:00] [Server thread/ERROR]: Could not pass event X
[00:07:00] [Server thread/ERROR]: Could not pass event X
[00:08:00] [Craft Scheduler Thread - 53 - ImageFrame/WARN]: java.io.IOException: Unable to download image
[00:08:00] [Craft Scheduler Thread - 53 - ImageFrame/WARN]: 	at java.base/java.lang.Thread.run(Unknown Source)
[00:08:00] [Craft Scheduler Thread - 53 - ImageFrame/WARN]: Caused by: java.io.IOException: Image over max file size
[00:08:00] [Craft Scheduler Thread - 53 - ImageFrame/WARN]: 	... 6 more
LOG
	cat > "$purpur/gc.log" << GC
[2026-01-01T00:00:00.000+0100][info][gc] GC(1) Pause Young (Normal) (G1 Evacuation Pause) 2781M->1215M(4096M) 900.714ms
[$(date +%FT%T).000+0100][info][gc] GC(2) Pause Young (Normal) (G1 Evacuation Pause) 2781M->1024M(4096M) 30.714ms
GC
	page=$(server_status part minecraft)
	assertContains "logged in before midnight" "$page" "stale 23:00"
	assertContains "$page" ".bob 00:02"
	assertNotContains "left" "$page" "alice"
	assertContains "$page" "needs 1.0 of 4.0 GiB, longest pause 30 ms in 1h"
	assertContains "$page" "2 errors, 2 warnings, 1x cant keep up since 00:01"
	assertContains "$page" "2x Could not pass event X"
	log_page=$(WTF_WIDGET_WIDTH=0 server_status part minecraft_log)
	assertContains "$log_page" "00:06:00 $(printf '\033[31m')Could not pass event X"
	assertContains "$log_page" "00:04:00 alice lost connection"
}

testRebootNeeded() {
	assertNotContains "$(server_status)" "reboot"
	ln -sfn /other "$SHUNIT_TMPDIR/current"
	assertContains "$(server_status)" "reboot    needed"
}

testLogin() {
	page=$(server_status login)
	assertTrue "$(printf '%s\n' "$page" | wc -l) lines dont fit" "[ $(printf '%s\n' "$page" | wc -l) -le 20 ]"
	for part in "nothing broken" "  disk " "  backup " "  apply " "  version   26.3" "  updates   1 NEWER, 2 to"; do
		assertContains "$page" "$part"
	done
	assertNotContains "too wide" "$page" "on main pc"
	for number in 1 2 3 4 5 6 7 8 9 10 11 12; do row "check$number" 'Connection failed'; done > "$SHUNIT_TMPDIR/summary"
	page=$(server_status login)
	assertEquals "BROKEN: 12" "$(printf '%s\n' "$page" | head -n 1)"
	assertTrue "many problems dont fit" "[ $(printf '%s\n' "$page" | wc -l) -le 20 ]"
}

testChecksOfAllGroups() {
	for group in system networks protocols minecraft; do
		row "$group-only" 'Not monitored' > "$SHUNIT_TMPDIR/summary-$group"
	done
	row broken 'Does not exist' >> "$SHUNIT_TMPDIR/summary-system"
	page=$(server_status part checks)
	for group in system networks protocols minecraft; do
		assertContains "$page" "  $(printf %-9s "$group") sshd $group-only"
	done
	colored=$(WTF_WIDGET_WIDTH=0 server_status part checks)
	assertContains "$colored" "$(printf '\033[32msshd\033[0m \033[33msystem-only\033[0m \033[31mbroken')"
}

# each box of wtf
testParts() {
	parts=$(sed -n 's/^ *args: \[part, \(.*\)\]/\1/p' home/dot_config/wtf/config.yml)
	assertContains "$parts" status
	for part in $parts; do
		server_status part "$part" > /dev/null || fail "part $part fails"
		assertNotNull "$part" "$(server_status part "$part")"
	done
	assertContains "$(server_status part nope)" "no part nope"
}

# 1 missing thing doesnt stop the rest
testMissingFiles() {
	rm "$channels"
	rm "$SHUNIT_TMPDIR/snapshot"
	page=$(server_status)
	assertContains "$page" "packages  from unknown"
	assertContains "$page" "age of guix packages unknown"
	assertContains "$page" "no status yet"
	assertContains "$(server_status login)" "no status yet"
}

testPublicPage() {
	days_ago 20 "$copy"
	page=$(server_status public)
	assertEquals "main pc isnt their business" "nothing broken, 1 checks ok" "$(printf '%s\n' "$page" | head -n 1)"
	for private in "copy on main pc" "copied + tested" "sizes" "growth" "traffic" "last 24h" "packages  " "online  " "java  " "waiting" "$home" "$backups"; do
		assertNotContains "$private is public" "$page" "$private"
	done
	for detail in sshd LuckPerms "reachable at"; do assertContains "$page" "$detail"; done
	# ChatQuestions.java shows it in chat, also when its too old
	days_ago 3 "$backups/last-success"
	assertEquals 1 "$(server_status public | grep -c '^last backup: ')"
}

# default view has private things
testSnapshotIsPublicOne() {
	assertTrue "grep -q '\"\$1\" public' guix/server/monitoring/status-snapshot.sh"
}

. shunit2
