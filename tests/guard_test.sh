#!/bin/sh
# checks: home/dot_agents/skills/imsleeping/guard.jq
guard=${GUARD:-$PWD/home/dot_agents/skills/imsleeping/guard.jq}

decision() { # <command> [jq args]
	command=$1
	shift
	jq -n --arg command "$command" '{tool_input: {command: $command}}' |
		jq "$@" -f "$guard" | jq -r .hookSpecificOutput.permissionDecision
}

testAsleepDeniesAll() {
	while IFS= read -r line; do
		assertEquals "$line" deny "$(decision "$line")"
	done <<- 'END'
		git push
		cd repo && git push origin main
		git -C "/some dir" push
		sh -c 'git push'
		echo "$(git push)"
		echo 'text' | git push
		echo it\'s; git push; echo 'done'
		git reset --hard HEAD~1
		git add -A
		git add .
		git add '*'
		git commit -am 'message'
		git commit --all -m x
		chezmoi apply
		sudo chezmoi update
		timeout 60 chezmoi -v apply
		git commit -m "x" -m "Co-Authored-By: Claude <noreply@anthropic.com>"
	END
}

testAwakeAsksOrDenies() {
	while IFS='|' read -r expected line; do
		assertEquals "$line" "$expected" "$(decision "$line" --arg awake 1)"
	done <<- 'END'
		ask|git push
		ask|git reset --hard
		ask|chezmoi apply ~/.config/fish
		deny|git add -A
		deny|git add -A && git push
		deny|git commit -m 'x' -m 'Generated with Claude Code'
	END
}

testTextIsNoCommand() {
	while IFS= read -r line; do
		assertEquals "$line" '' "$(decision "$line")"
	done <<- 'END'
		grep "git push" file
		sed -i 's|chezmoi apply a|chezmoi apply a b|' file
		git commit -m 'never do; git push' -- file
		git commit -m 'fix -a flag' -- file
		git add home/file
		git commit -m 'claude settings' -- file
		git log --grep 'Co-Authored-By: Claude'
		chezmoi diff
		chezmoi re-add ~/.agents/settings.json
		git stash list
	END
}

testHeredocIsText() {
	assertEquals 'text' '' "$(decision "cat > notes << 'E'
git push
chezmoi apply
E
ls")"
	assertEquals 'after it' deny "$(decision "cat > notes << 'E'
text
E
git push")"
	assertEquals 'shell runs it' deny "$(decision "sh << 'E'
git push
E")"
	assertEquals 'credit in it' deny "$(decision "git commit -F - << 'E'
fix

Co-Authored-By: Claude
E")"
	assertEquals 'multiple lines' deny "$(decision "ls
git push")"
}

# shellcheck disable=SC1091
. shunit2
