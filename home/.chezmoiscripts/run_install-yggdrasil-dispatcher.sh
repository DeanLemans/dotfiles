#!/bin/sh
# etc/NetworkManager/dispatcher.d/90-yggdrasil in repo > /etc/NetworkManager/dispatcher.d/
# runs every apply, only asks for pw when the file changed
# needs networkmanager ∴ skipped everywhere else (guix server, bsds). nm wants
# the script executable + root owned, not writable by others
set -eu
. "$CHEZMOI_SOURCE_DIR/.lib/as_root.sh"

[ "$(uname -s)" = Linux ] || exit 0
[ -d /etc/NetworkManager ] || exit 0
install_root_file "$CHEZMOI_WORKING_TREE/etc/NetworkManager/dispatcher.d/90-yggdrasil" \
	/etc/NetworkManager/dispatcher.d/90-yggdrasil 755
