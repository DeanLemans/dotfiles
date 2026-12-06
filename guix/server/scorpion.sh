#!/bin/sh
# scorpion (zzo38 draft) on plain tcp 1517 (no tls), run per connection by shepherd.
# request = "R <url>" (R = receive, the only subprotocol that has to exist, no ranges).
# response = "20 <size> <type>" + the page, "51 reason" when missing
. "$1"
IFS= read -r line || exit 0
line=$(printf '%s' "$line" | tr -d '\r')
case ${line%% *} in
	R) ;;
	*) printf '59 only the R subprotocol, no ranges\r\n'; exit 0 ;;
esac
if file=$(resolve "$(url_path "${line#* }")"); then
	printf '20 %s text/gemini;charset=utf-8\r\n' "$(wc -c < "$file" | tr -d ' ')"
	cat "$file"
else
	printf '51 not found\r\n'
fi
