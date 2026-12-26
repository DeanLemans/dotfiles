#!/bin/sh
set -u
failed=0
"$HOME/.local/bin/link-agents" || failed=1
"$HOME/.local/bin/start-user-daemons" || failed=1
exit "$failed"
