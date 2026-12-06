#!/bin/sh
# quick checks before a reconfigure (that takes minutes): every .scm reads, every script parses
# `guix/check.sh server` also evaluates the config on the server (dry run, installs nothing,
# a few minutes): catches what the quick checks cant
set -eu
cd "$(dirname "$0")/.."
failed=0
for file in guix/server/*.scm; do
	# gexp syntax is not plain scheme, turned into quasiquote for the reader
	sed 's/#\$@/,@/g; s/#\$/,/g; s/#~/`/g' "$file" |
		guile -c '(let loop () (unless (eof-object? (read)) (loop)))' 2> /dev/null ||
		{ echo "unreadable: $file" >&2; failed=1; }
done
for file in guix/server/*.sh guix/*.sh site/build.sh home/dot_local/bin/executable_*; do
	head -n 1 "$file" | grep -q '^#!/bin/sh' || continue
	sh -n "$file" || { echo "syntax: $file" >&2; failed=1; }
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
