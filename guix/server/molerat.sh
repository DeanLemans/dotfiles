#!/bin/sh
# molerat (v0.1.0-alpha) on tls 2693, socat does the tls and runs this per connection. only
# "get host/path": the rest of the request (headers) is ignored. status 10 ok, 31 invalid, 32 missing
. "$1"
IFS= read -r line || exit 0
line=$(printf '%s' "$line" | tr -d '\r')
case $line in
	'get '*) ;;
	*) printf '31\r\nmessage:read only, only get\r\n\r\n'; exit 0 ;;
esac
target=${line#get }
case $target in
	*/*) path=/${target#*/} ;;
	*) path=/ ;;
esac
if file=$(resolve "$path"); then
	printf '10\r\nmessage:Success\t\r\ntype:text/plain\t\r\nlength:%s\t\r\nhash:%s\r\n\r\n' \
		"$(wc -c < "$file" | tr -d ' ')" "$(sha256sum "$file" | cut -d' ' -f1)"
	cat "$file"
else
	printf '32\r\nmessage:Not found\r\n\r\n'
fi
