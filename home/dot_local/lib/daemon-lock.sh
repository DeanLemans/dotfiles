# daemon_lock <name>: 0 = we own lock, 1 = already runs
# fixed place ≠ XDG_RUNTIME_DIR ∵ not every starter has it = 2 daemons. survives reboots ∴ pid only counts when process really is <name>
daemon_lock() {
	_lock=$HOME/.cache/$1.pid
	mkdir -p "${_lock%/*}"
	_pid=$(cat "$_lock" 2> /dev/null) || _pid=
	if [ -n "$_pid" ] && [ "$_pid" != "$$" ] && ps -o args= -p "$_pid" 2> /dev/null | grep -q "$1"; then
		return 1
	fi
	# started at same time: last one to write wins, others see that after a second
	printf '%s\n' "$$" > "$_lock"
	sleep 1
	[ "$(cat "$_lock")" = "$$" ] || return 1
	trap '[ "$(cat "$_lock" 2> /dev/null)" != "$$" ] || rm -f "$_lock"' EXIT
}
