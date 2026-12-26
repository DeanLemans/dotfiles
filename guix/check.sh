#!/bin/sh
# quick checks before commit/reconfigure. needs chezmoi guile shellcheck shfmt shunit2 jq yq bsdtar wak qjs nft uv (first time downloads ~60 MB)
# `guix/check.sh minecraft` also tests w/ real game + jars, after changing datapacks/plugins (needs java 25+, first time ~180 MB)
# `guix/check.sh config` also loads server config here w/ pinned guix, no build + no server (needs guix, first time after new pins minutes)
# `guix/check.sh server` also evaluates config on server (dry run, few minutes)
set -eu
set -o pipefail
cd "$(dirname "$0")/.."
for tool in chezmoi guile shellcheck shfmt shunit2 jq yq bsdtar wak qjs nft uv; do
	command -v "$tool" > /dev/null || {
		echo "check: no $tool installed" >&2
		exit 1
	}
done
# tests run next to the lint, only output of failed ones gets shown
results=$(mktemp -d)
trap 'rm -rf "$results"' EXIT
[ "${1:-}" = minecraft ] && game_test=tests/minecraft/game_test.sh || game_test=
for file in tests/*_test.sh $game_test; do
	{ sh "$file" > "$results/${file##*/}" 2>&1 && rm "$results/${file##*/}"; } &
done
failed=0
for file in guix/*.scm guix/server/*.scm guix/server/*/*.scm; do
	# gexp syntax ≠ plain scheme ∴ quasiquote for reader
	sed 's/#\$@/,@/g; s/#\$/,/g; s/#~/`/g' "$file" |
		guile -c '(let loop () (unless (eof-object? (read)) (loop)))' 2> /dev/null ||
		{
			echo "unreadable: $file" >&2
			failed=1
		}
done
# *.sh or #!/bin/sh, templates as they get installed
script() {
	case $1 in
		*.tmpl) chezmoi --source "$PWD" execute-template < "$1" ;;
		*) cat "$1" ;;
	esac
}
fail() {
	echo "$1: $2" >&2
	failed=1
}
files=$(git ls-files -co --exclude-standard | while IFS= read -r file; do
	[ -f "$file" ] || continue
	case $file in
		*.sh) echo "$file" ;;
		# no head | grep: w/ pipefail early exit of grep can fail it
		*) awk 'NR == 1 { found = /^#!\/bin\/sh/; exit } END { exit !found }' "$file" && echo "$file" || : ;;
	esac
done)
for file in $files; do
	case $file in
		# split words on purpose
		*install-packages.sh | *link-agents-watch) allow=SC2086 ;;
		*) allow= ;;
	esac
	script "$file" | sh -n || fail syntax "$file"
	script "$file" | shellcheck -s sh ${allow:+-e "$allow"} - || fail shellcheck "$file"
	script "$file" | shfmt -p -ci -sr --filename "$file" -d || fail shfmt "$file"
done
wait
for result in "$results"/*; do
	[ -e "$result" ] || continue
	cat "$result" >&2
	fail test "${result##*/}"
done
[ "$failed" -eq 0 ] || exit 1
echo "check ok"
if [ "${1:-}" = config ]; then
	guix time-machine -C guix/channels.scm -- repl guix/check-config.scm
	echo "config ok"
fi
[ "${1:-}" = server ] || exit 0

shared() { sed -n "s/^$1 *= *\"\{0,1\}\([^\"# ]*\).*/\1/p" home/.chezmoidata.toml; }
# working tree incl uncommitted + new files. login shell there is fish ∴ sh -c
git ls-files -co --exclude-standard -- .chezmoiroot guix home |
	while IFS= read -r file; do [ ! -e "$file" ] || printf '%s\n' "$file"; done |
	tar -cf - -T - |
	ssh "$(shared serverUser)@$(shared serverAddress)" 'sh -c "
		set -e
		PATH=/run/current-system/profile/bin:\$PATH
		dir=\$(mktemp -d)
		trap \"rm -rf \$dir\" EXIT
		tar -xf - -C \$dir
		cd \$dir
		guix time-machine -C guix/channels.scm -- system build --dry-run guix/server/config.scm
	"'
echo "server dry run ok"
