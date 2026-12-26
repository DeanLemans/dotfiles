#!/bin/sh
# asks for pw only when file changed
set -eu
. "$CHEZMOI_SOURCE_DIR/.lib/as_root.sh"

command -v systemctl > /dev/null && systemctl is-active -q systemd-resolved || exit 0
from=$CHEZMOI_WORKING_TREE/etc/systemd/resolved.conf.d/dns-over-tls.conf
to=/etc/systemd/resolved.conf.d/dns-over-tls.conf
! cmp -s "$from" "$to" || exit 0
install_root_file "$from" "$to"
# not when i said no
! cmp -s "$from" "$to" || as_root systemctl restart systemd-resolved
