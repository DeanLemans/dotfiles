#!/bin/sh
# guix/server/minecraft/world/datapacks: the server only logs a broken reference ∴ checked here
packs=guix/server/minecraft/world/datapacks
# namespaces of other packs (the zips) + vanilla, the server pack overrides some of their files
others='afk_announcer matcha minecraft'

# ns:path of what a pack has: kind = function (.mcfunction) or advancement (.json)
defined() { # pack kind extension
	find "$1/data" -path "*/data/*/$2/*$3" | sed "s|^$1/data/\([^/]*\)/$2/\(.*\)$3$|\1:\2|"
}

# references outside $others that the pack doesnt have
missing() { # pack kind extension, references on stdin
	sort -u | while IFS= read -r reference; do
		[ -n "$reference" ] || continue
		case " $others " in *" ${reference%%:*} "*) continue ;; esac
		defined "$1" "$2" "$3" | grep -qxF -- "$reference" || echo "$reference"
	done
}

testJsonParses() {
	broken=$(find "$packs" \( -name '*.json' -o -name pack.mcmeta \) -exec sh -c '
		for file; do jq -e . "$file" > /dev/null 2>&1 || echo "$file"; done' sh {} +)
	assertEquals "not json" "" "$broken"
}

testFunctionsExist() {
	for pack in "$packs"/*/; do
		pack=${pack%/}
		# function + schedule function in functions, "function": in advancement rewards, function tags
		{
			find "$pack" -name '*.mcfunction' -exec cat {} + | grep -o 'function [a-z0-9_.-]*:[a-z0-9_/.-]*' | cut -d' ' -f2
			find "$pack" -path '*/advancement/*.json' -exec jq -r '.rewards.function // empty' {} +
			find "$pack" -path '*/tags/function/*.json' -exec jq -r '.values[] | select(startswith("#") | not)' {} +
		} > "$SHUNIT_TMPDIR/references"
		assertEquals "functions missing in $pack" "" "$(missing "$pack" function .mcfunction < "$SHUNIT_TMPDIR/references")"
	done
}

testAdvancementsExist() {
	for pack in "$packs"/*/; do
		pack=${pack%/}
		find "$pack" -name '*.mcfunction' -exec cat {} + |
			grep -oE 'advancement (grant|revoke) [^ ]+ (only|from|until|through) [a-z0-9_.-]+:[a-z0-9_/.-]+' |
			sed 's/.* //' > "$SHUNIT_TMPDIR/references"
		assertEquals "advancements missing in $pack" "" "$(missing "$pack" advancement .json < "$SHUNIT_TMPDIR/references")"
	done
}

. shunit2
