#!/bin/sh
# runs as the user minecraft (shepherd). players type !status or !backup in chat, the answer goes
# to only them. fixed commands: nothing a player types gets run or passed on, the name has to look
# like a minecraft name (. = bedrock players)
. /etc/minecraft/env
cd "$HOME" || exit 1
cache=$HOME/.cache/mc-watch-status

console() { # command
	zellij --session purpur action write-chars --pane-id terminal_0 "$1" < /dev/null &&
		zellij --session purpur action write --pane-id terminal_0 13 < /dev/null
}

reply() { # player, lines on stdin
	while IFS= read -r line; do
		console "tellraw $1 $(jq -cn --arg line "$line" '$line')"
	done
}

status_lines() {
	# mc status asks modrinth ∴ at most once a minute however often people type it
	if [ ! -f "$cache" ] || [ $(($(date +%s) - $(date -r "$cache" +%s))) -ge 60 ]; then
		sh /etc/minecraft/mc status > "$cache" || echo "mc status failed" >> "$cache"
	fi
	# chat has no fixed width ∴ squeeze the columns
	grep -E '^(minecraft |  purpur |  velocity |updates:|mc status failed)|NEWER' "$cache" | sed 's/^ *//; s/  */ /g'
}

backup_line() {
	if made=$(date -r /var/backups/last-success '+%F %R' 2> /dev/null); then
		echo "last backup: $made"
	else
		echo "last backup: never"
	fi
}

# -F: follows the new latest.log after a restart. -n 0: old chat stays unanswered
tail -n 0 -F "$HOME/purpur-server/logs/latest.log" |
	sed -u -n 's/^\[[0-9:]*\] \[Async Chat Thread - #[0-9]*\/INFO\]: \(\[Not Secure\] \)\{0,1\}<\(\.\{0,1\}[A-Za-z0-9_]\{1,16\}\)> !\([a-z]*\)$/\2 \3/p' |
	while read -r player command; do
		case $command in
			status) status_lines | reply "$player" ;;
			backup) backup_line | reply "$player" ;;
		esac
	done
