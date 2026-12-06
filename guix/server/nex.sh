#!/bin/sh
# nex (port 1900), run per connection by shepherd (stdin/stdout = the socket).
# client sends a path + newline, we send that file of the gemtext tree back
root=/srv/site/gemini
IFS= read -r path || exit 0
path=$(printf '%s' "$path" | tr -d '\r')
# paths on the site are lowercase a-z 0-9 . _ - / only (build.sh slug)
case $path in
	*..* | *[!a-z0-9._/-]*) echo "bad path"; exit 0 ;;
esac
path=${path#/}
case $path in
	'' | */) path=${path}index.gmi ;;
esac
if [ -f "$root/$path" ]; then
	cat "$root/$path"
else
	echo "not found"
fi
