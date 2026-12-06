#!/bin/sh
# spartan (port 300), run per connection by shepherd. request: "host path length\r\n",
# an upload body after it is ignored. response: "2 text/gemini\r\n" + the file
root=/srv/site/gemini
IFS=' ' read -r host path length || exit 0
path=$(printf '%s' "$path" | tr -d '\r')
case $path in
	*..* | *[!a-z0-9._/-]*) printf '4 bad path\r\n'; exit 0 ;;
esac
path=${path#/}
case $path in
	'' | */) path=${path}index.gmi ;;
esac
if [ -f "$root/$path" ]; then
	printf '2 text/gemini\r\n'
	cat "$root/$path"
else
	printf '4 not found\r\n'
fi
