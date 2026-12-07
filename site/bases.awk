# an obsidian base > html table(s), or gemtext links
#   awk -v ext=html|gmi -v this=</page that shows it> -f lib.awk -f bases.awk file.base pages.tsv links
# only what the vault uses: table views, `and` of `property == "x"`, file.tags.contains("x"),
# file.hasTag("x"), !this.file.hasLink(file), order, sort + property displayName. anything else
# stops the build, so a table never shows wrong rows
# pages.tsv: slug title path type category tags created modified description id
function fail(why) {
	print FILENAME_BASE ": " why > "/dev/stderr"
	failed = 1
	exit 1
}
function unquote(s) {
	if (s ~ /^".*"$/) {
		s = substr(s, 2, length(s) - 2)
		gsub(/\\"/, "\"", s)
	} else if (s ~ /^'.*'$/) {
		s = substr(s, 2, length(s) - 2)
		gsub(/''/, "'", s)
	}
	return s
}
function value(row, property,    n, part) {
	if (property == "file.name") {
		n = split(field[row, 3], part, "/")
		return part[n]
	}
	if (!(property in column)) fail("unknown property " property)
	return field[row, column[property]]
}
function tagged(row, tag, nested,    n, i, one) {
	n = split(field[row, 6], one, ",")
	for (i = 1; i <= n; i++)
		if (one[i] == tag || (nested && index(one[i], tag "/") == 1)) return 1
	return 0
}
function matches(row, filter,    argument, at) {
	if (filter == "!this.file.hasLink(file)")
		return !(("/" field[row, 1]) in linked)
	if (filter ~ /^file\.(tags\.contains|hasTag)\(".*"\)$/) {
		argument = filter
		sub(/^[^(]*\("/, "", argument)
		sub(/"\)$/, "", argument)
		return tagged(row, argument, filter ~ /hasTag/)
	}
	if (filter ~ /^[a-z]+ == ".*"$/) {
		at = index(filter, " == ")
		return value(row, substr(filter, 1, at - 1)) == substr(filter, at + 5, length(filter) - at - 5)
	}
	fail("unknown filter " filter)
}
BEGIN {
	column["title"] = 2
	column["type"] = 4
	column["category"] = 5
	column["tags"] = 6
	column["created"] = 7
	column["modified"] = 8
	column["description"] = 9
	column["id"] = 10
	FILENAME_BASE = ARGV[1]
}
# the base file
FILENAME == ARGV[1] {
	line = $0
	sub(/[ \t\r]+$/, "", line)
	if (line == "") next
	indent = match(line, /[^ ]/) - 1
	sub(/^ +/, "", line)
	if (indent == 0) {
		if (line != "views:" && line != "properties:") fail("unknown key " line)
		top = line
		next
	}
	if (top == "properties:") {
		if (indent == 2) { property = line; sub(/:$/, "", property) }
		else if (line ~ /^displayName: /) { sub(/^displayName: /, "", line); shown[property] = unquote(line) }
		else fail("unknown property setting " line)
		next
	}
	if (indent == 2 && line ~ /^- type: /) {
		if (line != "- type: table") fail("only table views, not " line)
		views++
		section = ""
		next
	}
	if (indent == 4) {
		section = ""
		if (line ~ /^name: /) { sub(/^name: /, "", line); viewname[views] = unquote(line) }
		else if (line == "filters:" || line == "order:" || line == "sort:") section = line
		else if (line == "columnSize:" || line ~ /^rowHeight: /) section = "looks"
		else if (line != "sort: []") fail("unknown view setting " line)
		next
	}
	if (section == "looks") next
	if (section == "filters:") {
		if (line == "and:") next
		if (line !~ /^- /) fail("only `and` filters, not " line)
		filters[views, ++nfilters[views]] = unquote(substr(line, 3))
	} else if (section == "order:" && line ~ /^- /) {
		columns[views, ++ncolumns[views]] = substr(line, 3)
	} else if (section == "sort:" && line ~ /^- property: /) {
		if (sortby[views] != "") fail("only one sort property")
		sortby[views] = substr(line, 13)
	} else if (section == "sort:" && line ~ /^direction: /) {
		descending[views] = (line == "direction: DESC")
	} else fail("unknown line " line)
	next
}
FILENAME == ARGV[2] {
	FS = "\t"
	$0 = $0
	rows++
	for (i = 1; i <= 10; i++) field[rows, i] = $i
	next
}
{
	split($0, pair, "\t")
	if (pair[1] == this) linked[pair[2]] = 1
}
END {
	if (failed) exit 1
	if (!views) fail("no views")
	for (v = 1; v <= views; v++) {
		if (!ncolumns[v]) columns[v, ++ncolumns[v]] = "file.name"
		by = sortby[v] == "" ? "file.name" : sortby[v]
		found = 0
		for (row = 1; row <= rows; row++) {
			for (i = 1; i <= nfilters[v]; i++) if (!matches(row, filters[v, i])) break
			if (i <= nfilters[v]) continue
			key = tolower(value(row, by))
			# insertion sort
			for (j = ++found; j > 1; j--) {
				if (descending[v] ? keys[j - 1] >= key : keys[j - 1] <= key) break
				keys[j] = keys[j - 1]
				order[j] = order[j - 1]
			}
			keys[j] = key
			order[j] = row
		}
		if (ext == "gmi") {
			print "## " viewname[v]
			print ""
			for (i = 1; i <= found; i++) print "=> /" field[order[i], 1] ".gmi " value(order[i], "file.name")
			print ""
			continue
		}
		print "<div class=\"scroll\"><table>"
		print "<caption>" esc(viewname[v]) "</caption>"
		printf "<thead><tr>"
		for (c = 1; c <= ncolumns[v]; c++) {
			property = columns[v, c]
			heading = (property in shown) ? shown[property] : property
			printf "<th scope=\"col\">%s</th>", esc(heading)
		}
		print "</tr></thead>"
		print "<tbody>"
		for (i = 1; i <= found; i++) {
			printf "<tr>"
			for (c = 1; c <= ncolumns[v]; c++) {
				property = columns[v, c]
				# like quartz: the file name + the title lead to the note
				if (property == "file.name" || property == "title")
					printf "<td><a href=\"/%s.html\">%s</a></td>", field[order[i], 1], esc(value(order[i], property))
				else
					printf "<td>%s</td>", esc(value(order[i], property))
			}
			print "</tr>"
		}
		print "</tbody>"
		print "</table></div>"
	}
}
