# sourced by the protocol scripts. site paths are lowercase a-z 0-9 . _ - / only (site/build.sh slug),
# anything else is refused ∴ no way out of the tree
PATH=/run/current-system/profile/bin
root=/srv/site/gemini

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
