#!/bin/sh
# root, timer: A record of both names = current public ipv4. each is own try
# dynv6 ipv6=- keeps AAAA empty ∵ it once filled in my main pcs
# url goes over stdin ∵ in arguments every user sees token in ps
status=0

if token=$(cat /run/secrets/dynv6-token); then
	printf 'url = "https://ipv4.dynv6.com/api/update?zone=de-deanste-dean-mc.v6.rocks&ipv4=auto&ipv6=-&token=%s"\n' "$token" |
		curl -fsS -m 30 -K - &&
		echo "dynv6 OK" || {
		echo "dynv6 failed"
		status=1
	}
else
	echo "dynv6 failed: no /run/secrets/dynv6-token"
	status=1
fi

# duckdns answers OK/KO w/ http 200 ∴ check body
if token=$(cat /run/secrets/duckdns-token); then
	printf 'url = "https://www.duckdns.org/update?domains=de-deanste-dean-mc&token=%s"\n' "$token" |
		curl -fsS -m 30 -K - | grep -qx OK &&
		echo "duckdns OK" || {
		echo "duckdns failed"
		status=1
	}
else
	echo "duckdns failed: no /run/secrets/duckdns-token"
	status=1
fi

exit "$status"
