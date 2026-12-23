# daemon_lock <name>: 0 = we own lock, 1 = already runs
# per user dir ≠ /tmp ∴ nobody can squat it. survives reboots ∴ pid only counts when process really is <name>
daemon_lock() {
	_lock=${XDG_RUNTIME_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}}/$1-$(id -u).lock
	mkdir -p "${_lock%/*}"
	if ! mkdir "$_lock" 2> /dev/null; then
		_pid=$(cat "$_lock/pid" 2> /dev/null) || _pid=
		if [ -n "$_pid" ] && kill -0 "$_pid" 2> /dev/null &&
			ps -o args= -p "$_pid" 2> /dev/null | grep -q "$1"; then
			return 1
		fi
		rm -rf "$_lock"
		mkdir "$_lock" || return 1
	fi
	printf '%s\n' "$$" > "$_lock/pid"
	trap 'rm -rf "$_lock"' EXIT
}
