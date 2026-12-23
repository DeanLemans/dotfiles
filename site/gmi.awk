# lowdown prints link inside sentence as bare `=> url` ∴ put its text back: -v labels=<url TAB text>
BEGIN {
	require_file(labels)
	while ((getline entry < labels) > 0) {
		tab = index(entry, "\t")
		url = substr(entry, 1, tab - 1)
		text[url, ++count[url]] = substr(entry, tab + 1)
	}
}
/^```/ { pre = !pre }
!pre && /^=> / {
	# same url twice: texts in order of appearance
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
