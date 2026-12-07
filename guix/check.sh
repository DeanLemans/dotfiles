#!/bin/sh
# quick checks before a commit / reconfigure: every .scm reads, every script passes sh -n,
# lint (shellcheck) + format (shfmt), then tests/. needs: guix install shellcheck shfmt shunit2
# `guix/check.sh server` also evaluates the config on the server (dry run, installs nothing,
# a few minutes): catches what the quick checks cant
set -eu
# POSIX.1-2024: a template that fails to render fails the check
set -o pipefail
cd "$(dirname "$0")/.."
PATH=$HOME/.guix-profile/bin:$PATH
for tool in shellcheck shfmt shunit2; do
	command -v "$tool" > /dev/null || {
		echo "check: no $tool (guix install shellcheck shfmt shunit2)" >&2
		exit 1
	}
done
failed=0
for file in guix/channels.scm guix/server/*.scm; do
	# gexp syntax is not plain scheme, turned into quasiquote for the reader
	sed 's/#\$@/,@/g; s/#\$/,/g; s/#~/`/g' "$file" |
		guile -c '(let loop () (unless (eof-object? (read)) (loop)))' 2> /dev/null ||
		{
			echo "unreadable: $file" >&2
			failed=1
		}
done
# every shell script (*.sh or #!/bin/sh), templates as they get installed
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
		*) head -n 1 "$file" | grep -aq '^#!/bin/sh' && echo "$file" || : ;;
	esac
done)
for file in $files; do
	case $file in
		# these split words on purpose
		*install-packages.sh | *link-agents-watch) allow=SC2086 ;;
		*) allow= ;;
	esac
	script "$file" | sh -n || fail syntax "$file"
	script "$file" | shellcheck -s sh ${allow:+-e "$allow"} - || fail shellcheck "$file"
	# not formatted yet
	[ "$file" = site/build.sh ] ||
		script "$file" | shfmt -p -ci -sr --filename "$file" -d || fail shfmt "$file"
done
for file in tests/*_test.sh; do
	sh "$file" || fail test "$file"
done
[ "$failed" -eq 0 ] || exit 1
[ "${1:-}" = server ] || exit 0

shared() { sed -n "s/^$1 *= *\"\{0,1\}\([^\"# ]*\).*/\1/p" home/.chezmoidata.toml; }
# the working tree as it is now, incl uncommitted + new files. the login shell there is fish ∴ sh -c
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
