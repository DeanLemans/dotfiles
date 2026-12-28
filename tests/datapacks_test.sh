#!/bin/sh
# checks: guix/server/minecraft/files/world/datapacks
# server only logs broken reference ∴ checked here
packs=guix/server/minecraft/files/world/datapacks
# other packs + vanilla
others='leash_fences|matcha|minecraft|mob_heads_powers'

# kind = function (.mcfunction)/advancement (.json). own packs use each others files
defined() { # kind extension
	find "$packs"/*/data -path "*/data/*/$1/*$2" | sed "s|^.*/data/\([^/]*\)/$1/\(.*\)$2$|\1:\2|"
}

# references outside $others own packs dont have
missing() { # kind extension, references on stdin
	defined "$1" "$2" > "$SHUNIT_TMPDIR/defined"
	sort -u | grep -vE "^($others):" | grep -vxF -f "$SHUNIT_TMPDIR/defined"
}

testJsonParses() {
	broken=$(find "$packs" \( -name '*.json' -o -name pack.mcmeta \) -exec sh -c '
		for file; do jq -e . "$file" > /dev/null 2>&1 || echo "$file"; done' sh {} +)
	assertEquals "not json" "" "$broken"
}

testFunctionsExist() {
	# also in advancement rewards + function tags
	{
		find "$packs" -name '*.mcfunction' -exec cat {} + | grep -o 'function [a-z0-9_.-]*:[a-z0-9_/.-]*' | cut -d' ' -f2
		find "$packs" -path '*/advancement/*.json' -exec jq -r '.rewards.function // empty' {} +
		find "$packs" -path '*/tags/function/*.json' -exec jq -r '.values[] | select(startswith("#") | not)' {} +
	} > "$SHUNIT_TMPDIR/references"
	assertEquals "functions missing" "" "$(missing function .mcfunction < "$SHUNIT_TMPDIR/references")"
}

testAdvancementsExist() {
	find "$packs" -name '*.mcfunction' -exec cat {} + |
		grep -oE 'advancement (grant|revoke) [^ ]+ (only|from|until|through) [a-z0-9_.-]+:[a-z0-9_/.-]+' |
		sed 's/.* //' > "$SHUNIT_TMPDIR/references"
	assertEquals "advancements missing" "" "$(missing advancement .json < "$SHUNIT_TMPDIR/references")"
}

testDialogsExist() {
	{
		find "$packs" -name '*.mcfunction' -exec cat {} + | grep -o 'dialog:"[a-z0-9_.-]*:[a-z0-9_/.-]*' | cut -d'"' -f2
		find "$packs" -path '*/tags/dialog/*.json' -exec jq -r '.values[] | select(startswith("#") | not)' {} +
		# buttons + links inside dialogs
		find "$packs" -path '*/data/*/dialog/*.json' ! -path '*/tags/*' -exec jq -r '.. | objects | .dialog? | strings' {} +
	} > "$SHUNIT_TMPDIR/references"
	assertEquals "dialogs missing" "" "$(missing dialog .json < "$SHUNIT_TMPDIR/references")"
}

. shunit2
