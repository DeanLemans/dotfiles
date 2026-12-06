#!/bin/sh
# nex: the client sends a path + newline, we send that file back
. "$1"
IFS= read -r path || exit 0
path=$(printf '%s' "$path" | tr -d '\r')
if file=$(resolve "$path"); then
	cat "$file"
else
	echo "not found"
fi
