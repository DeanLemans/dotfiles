# lowdown prints a link inside a sentence as a bare `=> url` under the block: put its text back
#   awk -v labels=<url TAB text per link, from prepare.awk> -f gmi.awk
BEGIN {
	while ((getline entry < labels) > 0) {
		tab = index(entry, "\t")
		url = substr(entry, 1, tab - 1)
		text[url, ++count[url]] = substr(entry, tab + 1)
	}
}
/^```/ { pre = !pre }
!pre && /^=> / {
	# the same url twice on a page: texts in order of appearance
	used[$2]++
	if (NF == 2 && ($2 in count)) {
		label = text[$2, used[$2] <= count[$2] ? used[$2] : count[$2]]
		gsub(/\*\*|__|`/, "", label)
		sub(/^[*_]/, "", label)
		sub(/[*_]$/, "", label)
		$0 = "=> " $2 " " label
	}
}
{ print }
