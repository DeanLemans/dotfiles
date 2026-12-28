#!/bin/sh
# checks: guix/server/nftables.conf
# broken rules = nft loads nothing = server w/o firewall. own network namespace ∴ no root + firewall here stays the same
testRulesLoad() {
	# placeholders filled like config.scm does it
	sed 's|@LAN_SUBNET@|192.168.0.0/24|; s|@MAIN_PC@|200::1|g; s|@SITE_RULES@|ip6 saddr 200::/7 tcp dport { 70, 80 } accept|
		s|@[A-Z]*_PORT@|1234|g' guix/server/nftables.conf > "$SHUNIT_TMPDIR/nftables.conf"
	assertEquals "" "$(unshare --user --map-root-user --net nft --file "$SHUNIT_TMPDIR/nftables.conf" 2>&1)"
}

. shunit2
