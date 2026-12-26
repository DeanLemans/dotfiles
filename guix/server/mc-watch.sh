#!/bin/sh
# answers !status, !backup + !help, only to who asked. ⚠ nothing player types gets run/passed on
# names must look like minecraft names (. = bedrock)
. /etc/minecraft/env
cd "$HOME" || exit 1

console() { # command
	sh /etc/minecraft/mc cmd purpur "$1"
}

reply() { # player, lines on stdin
	while IFS= read -r line; do
		console "tellraw $1 $(jq -cn --arg line "$line" '$line')"
	done
}

status_lines() {
	# whole page = 200+ lines, chat keeps 100 ∴ only what players care about
	# chat has no fixed width ∴ squeeze columns
	{ cat /run/server-status.txt 2> /dev/null || echo "no status yet, its written every 10 min"; } |
		sed 's/^ *//; s/  */ /g' |
		grep -E '^(written|last backup:|minecraft [0-9]|(purpur|velocity) (running|starting|stopping|stopped|failing|unknown)$|no status yet)'
}

# -F follows new latest.log, -n 0 = old chat stays unanswered
# vanilla: <name> msg, chat plugin: name: msg
tail -n 0 -F "$PURPUR_DIR/logs/latest.log" |
	sed -u -n -E 's/^\[[0-9:]*\] \[Async Chat Thread - #[0-9]*\/INFO\]: (\[Not Secure\] )?(<(\.?[A-Za-z0-9_]{1,16})> |(\.?[A-Za-z0-9_]{1,16}): )!([a-z]*)$/\3\4 \5/p' |
	while read -r player command; do
		case $command in
			# same dialog as on join + quick actions key
			help) console "dialog show $player welcome:help" ;;
			status) status_lines | reply "$player" ;;
			# server-status writes line
			backup) status_lines | grep -E '^(last backup|no status yet)' | reply "$player" ;;
		esac
	done
