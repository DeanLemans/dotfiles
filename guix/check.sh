#!/bin/sh
# quick checks before a reconfigure (that takes minutes): every .scm reads, every script parses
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
exit "$failed"
