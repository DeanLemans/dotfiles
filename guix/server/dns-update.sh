#!/bin/sh
# runs as root from a shepherd timer. keeps the A record of both names on the
# current public ipv4. each name is its own try, one failing doesnt skip the other
# (monit checks that both names answer on the minecraft port, so a failure shows on login)
# dynv6: ipv4. host = never an ipv6 address, ipv6=- keeps AAAA empty (the minipc has
# no public ipv6 + dynv6 once filled in my main pcs)
# tokens: /etc/dynv6-token + /etc/duckdns-token (root only, not in the repo)
PATH=/run/current-system/profile/bin
status=0

if token=$(cat /etc/dynv6-token); then
	curl -fsS -m 30 "https://ipv4.dynv6.com/api/update?zone=de-deanste-dean-mc.v6.rocks&ipv4=auto&ipv6=-&token=$token" \
		&& echo "dynv6 OK" || { echo "dynv6 failed"; status=1; }
else
	echo "dynv6 failed: no /etc/dynv6-token"
	status=1
fi

# duckdns answers OK/KO with http 200 ∴ check the body
if token=$(cat /etc/duckdns-token); then
	curl -fsS -m 30 "https://www.duckdns.org/update?domains=de-deanste-dean-mc&token=$token" | grep -qx OK \
		&& echo "duckdns OK" || { echo "duckdns failed"; status=1; }
else
	echo "duckdns failed: no /etc/duckdns-token"
	status=1
fi

exit "$status"
