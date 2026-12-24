#!/bin/sh
# server only logs broken reference ∴ checked here
packs=guix/server/minecraft/world/datapacks
# other packs + vanilla
others='leash_fences matcha minecraft mob_heads_powers'

# kind = function (.mcfunction)/advancement (.json)
defined() { # pack kind extension
	find "$1/data" -path "*/data/*/$2/*$3" | sed "s|^$1/data/\([^/]*\)/$2/\(.*\)$3$|\1:\2|"
}

# references outside $others pack doesnt have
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
		# also in advancement rewards + function tags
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

testDialogsExist() {
	for pack in "$packs"/*/; do
		pack=${pack%/}
		{
			find "$pack" -name '*.mcfunction' -exec cat {} + | grep -o 'dialog:"[a-z0-9_.-]*:[a-z0-9_/.-]*' | cut -d'"' -f2
			find "$pack" -path '*/tags/dialog/*.json' -exec jq -r '.values[] | select(startswith("#") | not)' {} +
		} > "$SHUNIT_TMPDIR/references"
		assertEquals "dialogs missing in $pack" "" "$(missing "$pack" dialog .json < "$SHUNIT_TMPDIR/references")"
	done
}

# own recipes have no unlock advancement ∴ given on join, else not in the recipe book
testOwnRecipesGiven() {
	assertEquals "$(defined "$packs/server" recipe .json | grep '^welcome:' | sort)" \
		"$(sed -n 's/^recipe give @s \(welcome:\)/\1/p' "$packs/server/data/welcome/function/commands.mcfunction" | sort)"
}

. shunit2
