#!/bin/sh
# shepherd service: deploy > java. stdin = .console fifo (mc cmd, mc console)
set -eu
. /etc/minecraft/env
server=${1:-}
case $server in
	purpur) cd "$PURPUR_DIR" ;;
	velocity) cd "$VELOCITY_DIR" ;;
	*)
		echo "usage: mc-run.sh purpur|velocity" >&2
		exit 1
		;;
esac
sh /etc/minecraft/mc-deploy.sh "$server"
# mc status compares it w/ applied system
readlink -f /etc/minecraft > .deployed-from
if [ ! -p .console ]; then
	rm -f .console
	mkfifo -m 600 .console
fi
# <>: also open for writing ∴ java never gets EOF. stdout > shepherd log ∵ latest.log rotates on every respawn
case $server in
	purpur)
		# keepalive: 30 s kicks slow pcs that freeze on the resource pack. same as read-timeout in velocity.toml
		# ⚠ 30 s w/o any packet still kicks, fixed number in the server
		exec java -Xms"$PURPUR_RAM" -Xmx"$PURPUR_RAM" \
			-XX:+UseG1GC -XX:+UnlockExperimentalVMOptions -XX:+DisableExplicitGC \
			-XX:+AlwaysPreTouch -XX:+UseTransparentHugePages -XX:+UseCompactObjectHeaders \
			-XX:G1NewSizePercent=30 -XX:G1MaxNewSizePercent=40 -XX:G1HeapRegionSize=8M \
			-XX:G1ReservePercent=20 -XX:G1MixedGCCountTarget=4 \
			-XX:InitiatingHeapOccupancyPercent=15 -XX:G1MixedGCLiveThresholdPercent=90 \
			-XX:G1RSetUpdatingPauseTimePercent=5 -XX:SurvivorRatio=32 \
			-XX:+PerfDisableSharedMem -XX:MaxTenuringThreshold=1 \
			'-Xlog:gc*:file=gc.log:time,uptime:filecount=5,filesize=10M' \
			-Dpaper.playerconnection.keepalive=60 \
			-jar purpur.jar --nogui --world-container "$MC_DATA_DIR" 0<> .console
		;;
	velocity)
		# geyser needs libcrypto, guix has no system one
		export LD_LIBRARY_PATH="$MC_OPENSSL_LIB"
		exec java -Xms512M -Xmx512M \
			-XX:+UseG1GC -XX:G1HeapRegionSize=4M -XX:+AlwaysPreTouch -XX:+UseCompactObjectHeaders \
			-jar velocity.jar 0<> .console
		;;
esac
