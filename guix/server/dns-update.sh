#!/bin/sh
# root, timer: A record of both names = current public ipv4. each is own try. $1 = dynv6 name, $2 = duckdns name
status=0

# url goes over stdin ∵ in arguments every user sees token in ps
update() { # provider, url w/o token, what answer has to be
	if token=$(cat "/run/secrets/$1-token") &&
		answer=$(printf 'url = "%s&token=%s"\n' "$2" "$token" | curl -fsS -m 30 -K -) &&
		printf '%s\n' "$answer" | grep -qx "$3"; then
		echo "$1 OK"
	else
		echo "$1 failed"
		status=1
	fi
}

# ipv6=- keeps AAAA empty ∵ it once filled in my main pcs
update dynv6 "https://ipv4.dynv6.com/api/update?zone=$1&ipv4=auto&ipv6=-" '.*'
# answers OK/KO w/ http 200 ∴ check body
update duckdns "https://www.duckdns.org/update?domains=${2%.duckdns.org}" OK

exit "$status"
