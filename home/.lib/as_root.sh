# runs command as root w/ whatever is installed, polkit first ∵ kde shows password popup
as_root() {
	_tool=$(root_tool_name)
	if [ -n "$_tool" ]; then
		"$_tool" "$@"
	else
		# su only takes 1 command string ∴ quote every arg
		_cmd=
		for _a in "$@"; do
			_cmd="$_cmd '$(printf '%s' "$_a" | sed "s/'/'\\\\''/g")'"
		done
		su root -c "$_cmd"
	fi
}

# also for paru --sudo. su ≠ sudo-like ∴ not in list
root_tool_name() {
	for t in run0 pkexec doas sudo pfexec; do
		if command -v "$t" > /dev/null 2>&1; then
			echo "$t"
			return
		fi
	done
}

# no terminal = no
ask_yes_no() {
	{ : < /dev/tty; } 2> /dev/null || return 1
	printf '%s [y/N] ' "$1" > /dev/tty
	read -r _answer < /dev/tty || return 1
	case $_answer in
		[yY] | [yY][eE][sS]) return 0 ;;
		*) return 1 ;;
	esac
}

# mode $3 (default 644). only if content, mode or owner differs + after asking
install_root_file() {
	if cmp -s "$1" "$2" && [ -n "$(find -H "$2" -prune -user root -perm "${3:-644}")" ]; then
		return 0
	fi
	if ! ask_yes_no "copy $1 to $2 (needs root)?"; then
		echo "skipped $2" >&2
		return 0
	fi
	as_root sh -c 'mkdir -p "$(dirname "$2")" && cp "$1" "$2" && chown 0:0 "$2" && chmod "$3" "$2"' sh "$1" "$2" "${3:-644}"
}

# config of non-base software. pkgsrc on illumos: set ETC_PREFIX=/opt/local/etc
etc_prefix() {
	if [ -n "${ETC_PREFIX:-}" ]; then
		echo "$ETC_PREFIX"
		return
	fi
	case $(uname -s) in
		*BSD | DragonFly) echo /usr/local/etc ;;
		*) echo /etc ;;
	esac
}
