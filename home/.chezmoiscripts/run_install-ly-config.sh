#!/bin/sh
# asks for pw only when file changed
# linux only ∵ config has linux paths ∴ would break login manager on bsd. sbin isnt always in PATH ∴ checked too
set -eu
. "$CHEZMOI_SOURCE_DIR/.lib/as_root.sh"

[ "$(uname -s)" = Linux ] || exit 0
PATH=$PATH:/usr/sbin:/sbin command -v ly > /dev/null 2>&1 || exit 0
install_root_file "$CHEZMOI_WORKING_TREE/etc/ly/config.ini" /etc/ly/config.ini
