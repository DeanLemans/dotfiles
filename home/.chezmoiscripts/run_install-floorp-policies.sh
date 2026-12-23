#!/bin/sh
# addons via policy file. asks for pw only when file changed
set -eu
. "$CHEZMOI_SOURCE_DIR/.lib/as_root.sh"

if ! command -v floorp > /dev/null 2>&1; then
	exit 0
fi
install_root_file "$CHEZMOI_WORKING_TREE/etc/floorp/policies.json" "$(etc_prefix)/floorp/policies/policies.json"
