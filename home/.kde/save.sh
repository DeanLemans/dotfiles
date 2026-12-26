#!/bin/sh
# copies live kde files into .kde/<machine>/ ∵ `chezmoi re-add` skips modify_ scripts
# only files that exist there. to track new one: create it there (+ modify_ script in dot_config)
set -eu
src=$(chezmoi source-path)
machine=$(chezmoi execute-template '{{ get . "machine" | default "main" }}')
if [ ! -d "$src/.kde/$machine" ]; then
	echo "save.sh: no $src/.kde/$machine, wrong machine in chezmoi config?" >&2
	exit 1
fi
failed=0
for f in "$src/.kde/$machine"/*; do
	n=$(basename "$f")
	case $n in
		kde-portals.conf) live="$HOME/.config/xdg-desktop-portal/$n" ;;
		*) live="$HOME/.config/$n" ;;
	esac
	if cp "$live" "$f"; then echo "saved $n"; else failed=1; fi
done
exit "$failed"
