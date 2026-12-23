# pages as tree of folders: -v show=<explorer|folder|breadcrumbs> -v current=<page> [-v ext=html|gmi] pages.tsv
# folder = page list of index page. folder is named after its index page

# pads numbers ∴ "2 a" < "10 a" like quartz
function sortkey(s,    out) {
	s = tolower(s)
	out = ""
	while (match(s, /[0-9]+/)) {
		out = out substr(s, 1, RSTART - 1) sprintf("%09d", substr(s, RSTART, RLENGTH) + 0)
		s = substr(s, RSTART + RLENGTH)
	}
	return out s
}

function addchild(parent, node) {
	kids[parent, ++nkids[parent]] = node
}

function display(node) {
	if (!(node in isdir)) return name[node]
	return (node in foldertitle) ? foldertitle[node] : rawname[node]
}

# order[1..n]: folders first, then by title
function sorted(parent, order,    n, i, j, key, node, tmp) {
	n = nkids[parent]
	for (i = 1; i <= n; i++) {
		node = kids[parent, i]
		order[i] = node
		key[node] = ((node in isdir) ? "d" : "f") sortkey(display(node))
	}
	for (i = 2; i <= n; i++) {
		tmp = order[i]
		for (j = i - 1; j >= 1 && key[order[j]] > key[tmp]; j--) order[j + 1] = order[j]
		order[j + 1] = tmp
	}
	return n
}

# index = first item ∵ link inside <summary> is not allowed
function explorer(parent, index_page,    n, i, order, node, open) {
	n = sorted(parent, order)
	print "<ul>"
	if (index_page != "")
		printf "<li><a href=\"/%s.html\"%s>Index</a></li>\n", index_page, (current == index_page ? " aria-current=\"page\"" : "")
	for (i = 1; i <= n; i++) {
		node = order[i]
		if (node in isdir) {
			open = (index(current "/", node "/") == 1) ? " open" : ""
			printf "<li><details%s><summary>%s</summary>\n", open, esc(display(node))
			explorer(node, indexpage[node])
			print "</details></li>"
		} else {
			printf "<li><a href=\"/%s.html\"%s>%s</a></li>\n", pageof[node], (current == pageof[node] ? " aria-current=\"page\"" : ""), esc(display(node))
		}
	}
	print "</ul>"
}

function folder(    count, order, i, node, page, text, item) {
	if (!sub(/\/index$/, "", current)) return
	count = sorted(current, order)
	if (!count) return
	if (ext == "html") {
		print "<nav aria-labelledby=\"folder-title\">"
		print "<h2 id=\"folder-title\">In this folder</h2>"
		print "<ul>"
	} else print "\n## In this folder\n"
	for (i = 1; i <= count; i++) {
		node = order[i]
		page = (node in isdir) ? indexpage[node] : pageof[node]
		text = display(node) ((node in isdir) ? "/" : "")
		if (ext == "html") {
			item = esc(text)
			# unlisted index has no link
			if (page != "") item = "<a href=\"/" page ".html\">" item "</a>"
			if (modified[node] != "") item = item " <time datetime=\"" modified[node] "\">" modified[node] "</time>"
			print "<li>" item "</li>"
		} else print (page != "" ? "=> /" page ".gmi " : "* ") text
	}
	if (ext == "html") print "</ul>\n</nav>"
}

function breadcrumbs(    n, seg, line, last, node, i, text) {
	n = split(current, seg, "/")
	if (n < 2) return
	line = "<a href=\"/index.html\">Home</a>"
	# index of folder = folder itself
	last = (seg[n] == "index") ? n - 2 : n - 1
	node = ""
	for (i = 1; i <= last; i++) {
		node = (node == "") ? seg[i] : node "/" seg[i]
		# folder w/ only unlisted notes is not in tree
		text = esc((node in isdir) ? display(node) : seg[i])
		line = line " / " ((node in indexpage) ? "<a href=\"/" indexpage[node] ".html\">" text "</a>" : text)
	}
	print "<nav aria-label=\"Breadcrumbs\"><p>" line "</p></nav>"
}

BEGIN { FS = "\t" }
{
	n = split($1, seg, "/")
	split($3, rawseg, "/")
	parent = ""
	for (i = 1; i < n; i++) {
		node = (parent == "") ? seg[i] : parent "/" seg[i]
		if (!(node in isdir)) {
			isdir[node] = 1
			rawname[node] = rawseg[i]
			addchild(parent, node)
		}
		parent = node
	}
	if (seg[n] == "index") {
		# index names + links its folder, root index = home link
		if (parent != "") {
			indexpage[parent] = $1
			foldertitle[parent] = $2
		}
	} else {
		node = (parent == "") ? seg[n] : parent "/" seg[n]
		pageof[node] = $1
		name[node] = $2
		modified[node] = $8
		addchild(parent, node)
	}
}
END {
	if (show == "explorer") explorer("", "")
	if (show == "folder") folder()
	if (show == "breadcrumbs") breadcrumbs()
}
