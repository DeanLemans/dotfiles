#!/bin/sh
# pins latest guix + nonguix combo nonguix ci evaluated + latest sops-guix
set -eu
cd "$(dirname "$0")"

ci=$(curl -fsSL 'https://cuirass.nonguix.org/eval/latest/channels.scm?spec=nonguix')
# only pins of the download ∵ its code that would run as me. who may sign channels (introduction) stays what channels.scm has
ci_commit() { # channel
	printf '%s\n' "$ci" | sed -n "/(name '$1)/,/(commit/s/.*(commit \"\([0-9a-f]\{40\}\)\").*/\1/p"
}
guix=$(ci_commit guix)
nonguix=$(ci_commit nonguix)
sops=$(git ls-remote https://github.com/fishinthecalculator/sops-guix.git refs/heads/main | cut -f1)
evaluation=$(printf '%s\n' "$ci" | sed -n 's|^;; \(https://cuirass.nonguix.org/eval/[0-9]*\)$|\1|p')
date=$(printf '%s\n' "$ci" | sed -n 's/^;; \([0-9-]* [0-9:]*\)$/\1/p')
[ -n "$guix" ] && [ -n "$nonguix" ] && [ -n "$sops" ] && [ -n "$evaluation" ] && [ -n "$date" ] || {
	echo "update-channels: no guix/nonguix/sops-guix commit, evaluation or date" >&2
	exit 1
}

pin() { # channel commit
	printf "/(name '%s)/,/(commit/s/(commit \"[0-9a-f]*\")/(commit \"%s\")/\n" "$1" "$2"
}
sed -e "$(pin guix "$guix")" -e "$(pin nonguix "$nonguix")" -e "$(pin sops-guix "$sops")" \
	-e "s|^;; https://cuirass.nonguix.org/eval/.*|;; $evaluation|" \
	-e "s/^;; [0-9-]* [0-9:]*\$/;; $date/" channels.scm > channels.scm.new
mv channels.scm.new channels.scm

./check.sh config
# evaluated ≠ built yet
guix time-machine -C channels.scm -- weather --substitute-urls=https://substitutes.nonguix.org \
	-e '(@ (nongnu packages linux) linux)' || {
	echo "update-channels: no prebuilt kernel for these pins, server would compile it for hours. run again later, old pins: git restore guix/channels.scm" >&2
	exit 1
}
# failed one says so itself, pins are still good
./newer-versions.sh || :
cd ..
exec lazygit
