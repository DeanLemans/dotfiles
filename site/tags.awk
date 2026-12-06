# frontmatter tags, one per line. both yaml forms: `tags: [a, b]` and a list of `  - a`
NR == 1 { next }
/^---$/ { exit }
/^tags:/ {
	sub(/^tags: */, "")
	gsub(/[\[\]"']/, "")
	n = split($0, tag, / *, */)
	for (i = 1; i <= n; i++) if (tag[i] != "") print tag[i]
	intags = 1
	next
}
intags && /^[ \t]*- / {
	sub(/^[ \t]*- */, "")
	gsub(/["']/, "")
	print
	next
}
{ intags = 0 }
