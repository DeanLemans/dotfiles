# table of contents from h2 + h3, ∅ w/ less than 2
# inside div = embed/canvas card ≠ heading of note
!depth && /^<h[23] id="/ {
	level[++count] = substr($0, 3, 1)
	id[count] = $0
	sub(/^[^"]*"/, "", id[count])
	sub(/".*/, "", id[count])
	text[count] = $0
	gsub(/<[^>]*>/, "", text[count])
	if (text[count] ~ /^[ \t]*$/) count--
}
{ depth += gsub(/<div/, "") - gsub(/<\/div>/, "") }
END {
	if (count < 2) exit
	print "<ul>"
	for (i = 1; i <= count; i++) {
		# h3 before first h2 stays on top
		if (level[i] == 2) under = 1
		nested = (level[i] == 3 && under)
		if (nested && !inside) print "<ul>"
		else if (!nested && inside) print "</li></ul></li>"
		else if (i > 1) print "</li>"
		inside = nested
		printf "<li><a href=\"#%s\">%s</a>", id[i], text[i]
	}
	print (inside ? "</li></ul>" : "") "</li>\n</ul>"
}
