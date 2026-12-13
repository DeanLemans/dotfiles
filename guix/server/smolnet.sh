#!/bin/sh
# the small protocols, run once per connection (shepherd, socat for the tls ones):
#   smolnet.sh nex|spartan|text|scorpion|scroll|molerat|finger|mercury|status
# one request line in, the page out. site paths are lowercase a-z 0-9 . _ - / only
# (site/build.sh slug), anything else is refused ∴ no way out of the tree
root=/srv/site/gemini
protocol=$1

# scheme://host[:port]/path > /path
url_path() {
	rest=${1#*://}
	case $rest in
		*/*) printf '/%s' "${rest#*/}" ;;
		*) printf '/' ;;
	esac
}

# /path > the file, nothing (and failure) when it is not a page
resolve() {
	path=${1%%[?#]*}
	case $path in
		*..* | *[!a-z0-9._/-]*) return 1 ;;
	esac
	path=${path#/}
	case $path in
		'' | */) path=${path}index.gmi ;;
	esac
	[ -f "$root/$path" ] || return 1
	printf '%s' "$root/$path"
}

# server-status for anyone, also from the internet: written every 10 min by status-snapshot.sh, read-only
server_status() {
	cat /run/server-status.txt 2> /dev/null || echo "no status yet, its written every 10 min"
}

case $protocol in
	# no request at all, ascii only
	mercury) exec tr -cd '\n\r -~' < "$root/index.gmi" ;;
	# `finger status@<server>` (yggdrasil + tor) = server_status, else the
	# front page. read first ∵ closing w/ the query unread can cut the answer off
	finger)
		IFS= read -r line
		case $(printf '%s' "$line" | tr -d '\r') in
			# finger -l sends /W first
			status | '/W status') ;;
			*) exec cat "$root/index.gmi" ;;
		esac
		server_status
		exit 0
		;;
	# http for browsers, whatever is asked: server_status as text. headers read till the empty line, same reason.
	# except the minecraft resource pack (minecraft.scm), vane sends players this url
	status)
		cr=$(printf '\r')
		IFS= read -r request || exit 0
		while IFS= read -r line; do
			case $line in '' | "$cr") break ;; esac
		done
		case $request in
			'GET /resourcepack.zip '*)
				pack=/etc/minecraft/resourcepack.zip
				printf 'HTTP/1.0 200 OK\r\nContent-Type: application/zip\r\nContent-Length: %d\r\nConnection: close\r\n\r\n' \
					"$(wc -c < "$pack")"
				cat "$pack"
				exit 0
				;;
		esac
		printf 'HTTP/1.0 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nConnection: close\r\n\r\n'
		server_status
		exit 0
		;;
esac

IFS= read -r line || exit 0
line=$(printf '%s' "$line" | tr -d '\r')

case $protocol in
	# the request is a path
	nex)
		if file=$(resolve "$line"); then
			cat "$file"
		else
			echo "not found"
		fi
		;;
	# "host path length", an upload body is ignored
	spartan)
		IFS=' ' read -r _ path _ << REQUEST
$line
REQUEST
		if file=$(resolve "$path"); then
			printf '2 text/gemini\r\n'
			cat "$file"
		else
			printf '4 not found\r\n'
		fi
		;;
	# textprotocol.org: one iri
	text)
		if file=$(resolve "$(url_path "$line")"); then
			printf '20 text/gemini\r\n'
			cat "$file"
		else
			printf '40 not found\r\n'
		fi
		;;
	# zzo38 draft: "R <url>" (R = receive, the only subprotocol that has to exist, no ranges)
	scorpion)
		case ${line%% *} in
			R) ;;
			*)
				printf '59 only the R subprotocol, no ranges\r\n'
				exit 0
				;;
		esac
		if file=$(resolve "$(url_path "${line#* }")"); then
			printf '20 %s text/gemini;charset=utf-8\r\n' "$(wc -c < "$file" | tr -d ' ')"
			cat "$file"
		else
			printf '51 not found\r\n'
		fi
		;;
	# scrollprotocol.us.to: "<url> <languages>", a "+" before the languages = abstract only.
	# answer: status + type, author, publish date, modification date, page
	scroll)
		uri=${line%% *}
		case $uri in
			scroll://*) ;;
			*)
				printf '59 bad request\r\n'
				exit 0
				;;
		esac
		if file=$(resolve "$(url_path "$uri")"); then
			printf '20 text/gemini; lang=en\r\nDean Lemans\r\n\r\n%s\r\n' "$(date -u -r "$file" +%Y-%m-%dT%H:%M:%SZ)"
			case ${line#* } in
				+*) head -n 1 "$file" ;;
				*) cat "$file" ;;
			esac
		else
			printf '51 not found\r\n'
		fi
		;;
	# v0.1.0-alpha: only "get host/path", headers ignored. 10 ok, 31 invalid, 32 missing
	molerat)
		case $line in
			'get '*) ;;
			*)
				printf '31\r\nmessage:read only, only get\r\n\r\n'
				exit 0
				;;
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
		;;
esac
