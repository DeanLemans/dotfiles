#!/bin/sh
# answers !status + !backup in chat, only to who asked. nothing a player types gets run or passed on,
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
	# status-snapshot.sh writes it every 10 min. chat has no fixed width ∴ squeeze columns
	{ cat /run/server-status.txt 2> /dev/null || echo "no status yet, its written every 10 min"; } |
		sed 's/^ *//; s/  */ /g'
}

# -F: follows a new latest.log. -n 0: old chat stays unanswered. vanilla chat is <name> msg, a chat
# plugin makes it name: msg
tail -n 0 -F "$PURPUR_DIR/logs/latest.log" |
	sed -u -n -E 's/^\[[0-9:]*\] \[Async Chat Thread - #[0-9]*\/INFO\]: (\[Not Secure\] )?(<(\.?[A-Za-z0-9_]{1,16})> |(\.?[A-Za-z0-9_]{1,16}): )!([a-z]*)$/\3\4 \5/p' |
	while read -r player command; do
		case $command in
			status) status_lines | reply "$player" ;;
			# server-status writes the line
			backup) status_lines | grep -E '^(last backup|no status yet)' | reply "$player" ;;
		esac
	done
