#!/bin/sh
# asks for pw only when file changed. nm wants script executable + root owned, not writable by others
set -eu
. "$CHEZMOI_SOURCE_DIR/.lib/as_root.sh"

[ "$(uname -s)" = Linux ] || exit 0
[ -d /etc/NetworkManager ] || exit 0
install_root_file "$CHEZMOI_WORKING_TREE/etc/NetworkManager/dispatcher.d/90-yggdrasil" \
	/etc/NetworkManager/dispatcher.d/90-yggdrasil 755
