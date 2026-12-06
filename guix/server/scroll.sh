#!/bin/sh
# scroll (scrollprotocol.us.to) on tls 5699, socat does the tls and runs this per connection.
# request = "<url> <languages>", a "+" before the languages asks for metadata + abstract only.
# response = "20 <type>", author, publish date, modification date, then the page
. "$1"
IFS= read -r line || exit 0
line=$(printf '%s' "$line" | tr -d '\r')
uri=${line%% *}
langs=${line#* }
case $uri in
	scroll://*) ;;
	*) printf '59 bad request\r\n'; exit 0 ;;
esac
if file=$(resolve "$(url_path "$uri")"); then
	printf '20 text/gemini; lang=en\r\nDean Lemans\r\n\r\n%s\r\n' "$(date -u -r "$file" +%Y-%m-%dT%H:%M:%SZ)"
	case $langs in
		+*) head -n 1 "$file" ;;
		*) cat "$file" ;;
	esac
else
	printf '51 not found\r\n'
fi
