#!/bin/sh
# root, every 5 min: mails me when smth breaks + when its fixed. $1 = server-status, $2 = my user
# has to be there/gone 2 times in a row ∴ restarts + applies dont mail. server or its internet down = no mail till its back
# mail account is a curl config: sops guix/secrets/secrets.yaml, see README
set -eu
export LC_ALL=C
mail_config=/run/secrets/alert-mail
state=/var/lib/server-alert
umask 077
mkdir -p "$state"
cd "$state"
touch last reported

# as me ∵ it looks at my home. own step ∴ crash stops here, no output would look like all fixed
found=$(s6-setuidgid "$2" env HOME="/home/$2" /bin/sh "$1" problems)
# colors, box lines + age change w/o anything new
printf '%s\n' "$found" |
	sed "s/$(printf '\033')\[[0-9;]*m//g; s/│/ /g; s/, [0-9]*[hd] ago//; s/  */ /g; s/^ //; s/ \$//; /./!d" | sort -u > now
# no monit = its rows are missing, not fixed
! grep -q '^monit ' now || sort -u -o now now reported

# new = in both runs, old stays till its gone in both
comm -12 last now > twice
sort -u last now | comm -12 - reported | sort -u - twice > next
comm -13 reported next > broken
comm -23 reported next > fixed

if [ -s broken ] || [ -s fixed ]; then
	subject=fixed
	[ ! -s broken ] || subject="broken: $(head -n 1 broken)"
	{
		sed -n 's/^mail-from *= *"\(.*\)"$/From: \1/p; s/^mail-rcpt *= *"\(.*\)"$/To: \1/p' "$mail_config"
		printf 'Subject: server %s\nDate: %s\n\n' "$subject" "$(date -R)"
		[ ! -s broken ] || printf 'BROKEN\n%s\n\n' "$(cat broken)"
		[ ! -s fixed ] || printf 'fixed\n%s\n\n' "$(cat fixed)"
		if [ -s next ]; then
			printf 'everything thats broken now\n%s\n' "$(cat next)"
		else
			echo "nothing broken anymore"
		fi
	} > mail
	# fails = stops here, next run tries again
	curl -fsS -m 60 --crlf -K "$mail_config" -T - < mail
	echo "mailed: $subject"
fi
mv next reported
mv now last
