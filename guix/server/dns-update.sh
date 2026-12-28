#!/bin/sh
# root, timer: A record of both names = current public ipv4. each is own try. $1 = dynv6 name, $2 = duckdns name
status=0
# ip dynv6 got last, gone after reboot ∴ sends again
sent=/run/dns-update-dynv6

# url goes over stdin ∵ in arguments every user sees token in ps
update() { # provider, url w/o token, what 1st line of answer has to be
	if token=$(cat "/run/secrets/$1-token") &&
		answer=$(printf 'url = "%s&token=%s"\n' "$2" "$token" | curl -fsS -m 30 -K -) &&
		printf '%s\n' "$answer" | head -n 1 | grep -qx "$3"; then
		echo "$1 OK"
	else
		echo "$1 failed"
		status=1
		return 1
	fi
}

# answers OK/KO w/ http 200 ∴ check body. verbose: 2nd line = my ip
ip=
if update duckdns "https://www.duckdns.org/update?domains=${2%.duckdns.org}&verbose=true" OK; then
	ip=$(printf '%s\n' "$answer" | sed -n 2p)
fi

# only when ip changed, their docs ask that + it hangs sometimes. no ip from duckdns = always
if [ -n "$ip" ] && [ "$ip" = "$(cat "$sent" 2> /dev/null)" ]; then
	echo "dynv6 already has this ip"
# ipv6=- keeps AAAA empty ∵ it once filled in my main pcs
elif update dynv6 "https://ipv4.dynv6.com/api/update?zone=$1&ipv4=auto&ipv6=-" '.*'; then
	echo "$ip" > "$sent"
fi

exit "$status"
