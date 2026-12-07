#!/bin/sh
# runs as root from a shepherd timer. keeps the A record of both names on the
# current public ipv4. each name is its own try, one failing doesnt skip the other
# (monit checks that both names answer on the minecraft port, so a failure shows on login)
# dynv6: ipv4. host = never an ipv6 address, ipv6=- keeps AAAA empty (the minipc has
# no public ipv6 + dynv6 once filled in my main pcs)
# tokens: /run/secrets/dynv6-token + /run/secrets/duckdns-token (sops, guix/secrets/secrets.yaml).
# the url goes to curl over stdin (-K -, printf is a builtin): in its arguments every user sees it in ps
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

# duckdns answers OK/KO with http 200 ∴ check the body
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
