#!/bin/sh
# spartan: request "host path length\r\n" (an upload body is ignored), response "2 text/gemini\r\n" + the file
. "$1"
IFS=' ' read -r host path length || exit 0
path=$(printf '%s' "$path" | tr -d '\r')
if file=$(resolve "$path"); then
	printf '2 text/gemini\r\n'
	cat "$file"
else
	printf '4 not found\r\n'
fi
