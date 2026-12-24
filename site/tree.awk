# pages as tree of folders: -v show=<explorer|folder|breadcrumbs> -v current=<page> [-v ext=html|gmi] [-v author=<name>] pages.tsv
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

# order[1..n]: folders first, then by title. 00 folders = rough stuff ∴ under the others
function sorted(parent, order,    n, i, j, key, node, tmp) {
	n = nkids[parent]
	for (i = 1; i <= n; i++) {
		node = kids[parent, i]
		order[i] = node
		key[node] = (!(node in isdir) ? "f" : rawname[node] ~ /^00/ ? "e" : "d") sortkey(display(node))
	}
	for (i = 2; i <= n; i++) {
		tmp = order[i]
		for (j = i - 1; j >= 1 && key[order[j]] > key[tmp]; j--) order[j + 1] = order[j]
		order[j + 1] = tmp
	}
	return n
}

function link(page, text) {
	return "<li><a href=\"/" page ".html\"" (current == page ? " aria-current=\"page\"" : "") ">" esc(text) "</a></li>\n"
}

function has_notes(folder,    i, node) {
	for (i = 1; i <= nkids[folder]; i++) {
		node = kids[folder, i]
		if (!(node in isdir) || has_notes(node)) return 1
	}
	return 0
}

# index = first item ∵ link inside <summary> is not allowed
function explorer(parent, index_page,    n, i, order, node, open) {
	n = sorted(parent, order)
	print "<ul>"
	if (index_page != "") printf "%s", link(index_page, "Index")
	for (i = 1; i <= n; i++) {
		node = order[i]
		if (node in isdir) {
			open = (index(current "/", node "/") == 1 && !(current in saved)) ? " open" : ""
			# all its notes are saved ones ∴ its index goes there too
			if ((node in had_saved) && !has_notes(node)) {
				if (node in indexpage) saved_folders = saved_folders link(indexpage[node], display(node))
				if (open != "") saved_open = open
				continue
			}
			printf "<li><details%s><summary>%s</summary>\n", open, esc(display(node))
			explorer(node, indexpage[node])
			print "</details></li>"
		} else {
			printf "%s", link(pageof[node], display(node))
		}
	}
	print "</ul>"
}

# notes someone else wrote: own fold-out under mine
function saved_notes(    i) {
	if (!nsaved) return
	printf "<details class=\"saved\"%s><summary>Saved from others (%d)</summary>\n<ul>\n%s", (current in saved ? " open" : saved_open), nsaved, saved_folders
	for (i = 1; i <= nsaved; i++) printf "%s", link(saved_page[i], saved[saved_page[i]])
	print "</ul>\n</details>"
}

function folder(    count, order, i, node, page, text) {
	if (!sub(/\/index$/, "", current)) return
	count = sorted(current, order)
	if (!count) return
	if (ext == "html") {
		print "<nav class=\"folder h-feed\" aria-labelledby=\"folder-title\">"
		print "<data class=\"p-name\" value=\"" esc(display(current)) "\"></data><data class=\"p-author\" value=\"" esc(author) "\"></data>"
		print "<h2 id=\"folder-title\">In this folder</h2>"
		print "<ul>"
	} else print "\n## In this folder\n"
	for (i = 1; i <= count; i++) {
		node = order[i]
		page = (node in isdir) ? indexpage[node] : pageof[node]
		text = display(node) ((node in isdir) ? "/" : "")
		if (ext == "html") printf "%s", note_item(page, text, modified[node], about[node], published[node])
		else print (page != "" ? "=> /" page ".gmi " : "* ") text
	}
	if (ext == "html") print "</ul>\n</nav>"
}

function breadcrumbs(    n, seg, line, last, node, i, text) {
	n = split(current, seg, "/")
	# index of folder = folder itself
	last = (seg[n] == "index") ? n - 2 : n - 1
	node = ""
	for (i = 1; i <= last; i++) {
		node = (node == "") ? seg[i] : node "/" seg[i]
		# folder w/ only unlisted notes is not in tree
		text = esc((node in isdir) ? display(node) : seg[i])
		line = line "<li>" ((node in indexpage) ? "<a href=\"/" indexpage[node] ".html\">" text "</a>" : text) "</li>"
	}
	if (line != "") print "<nav class=\"breadcrumbs\" aria-label=\"cool breadcrumbs\"><ol>" line "</ol></nav>"
}

BEGIN {
	FS = "\t"
	if (show !~ /^(explorer|folder|breadcrumbs)$/) stop_build("tree.awk cant show " show)
}
{
	page = $page_column["page"]
	title = $page_column["title"]
}
show == "explorer" && $page_column["source"] != "" {
	saved_page[++nsaved] = page
	saved[page] = title
	folder_page = page
	while (sub(/\/[^\/]*$/, "", folder_page)) had_saved[folder_page] = 1
	next
}
{
	n = split(page, seg, "/")
	split($page_column["path"], rawseg, "/")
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
			indexpage[parent] = page
			foldertitle[parent] = title
			about[parent] = $page_column["description"]
		}
	} else {
		node = (parent == "") ? seg[n] : parent "/" seg[n]
		pageof[node] = page
		name[node] = title
		modified[node] = $page_column["modified"]
		about[node] = $page_column["description"]
		# saved ones arent posts of mine ∴ not in h-feed
		if ($page_column["source"] == "") published[node] = $page_column["created"]
		addchild(parent, node)
	}
}
END {
	if (show == "explorer") {
		explorer("", "")
		saved_notes()
	}
	if (show == "folder") folder()
	if (show == "breadcrumbs") breadcrumbs()
}
