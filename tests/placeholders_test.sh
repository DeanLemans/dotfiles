#!/bin/sh
# checks: guix/server
# typo in @NAME@ = lands in config like that, only noticed once service breaks
testAllFilled() {
	used=$(grep -rohE '@[A-Z][A-Z0-9_]*@' guix/server/monitoring/monitrc guix/server/nftables.conf guix/server/minecraft/files | sort -u)
	# config.scm + minecraft.scm fill at build, mc-deploy.sh fills secrets
	filled=$(grep -hoE '(cons "|s\|)@[A-Z][A-Z0-9_]*@' guix/server/*.scm guix/server/*/*.scm guix/server/minecraft/mc-deploy.sh | sed 's/^[^@]*//' | sort -u)
	assertEquals "$filled" "$used"
}

. shunit2
