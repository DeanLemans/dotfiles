#!/bin/sh
# text:// (textprotocol.org) on plain tcp 1961, run per connection by shepherd.
# request = one iri line. response = "20 text/gemini" + the page, or "40 reason"
. "$1"
IFS= read -r iri || exit 0
iri=$(printf '%s' "$iri" | tr -d '\r')
if file=$(resolve "$(url_path "$iri")"); then
	printf '20 text/gemini\r\n'
	cat "$file"
else
	printf '40 not found\r\n'
fi
