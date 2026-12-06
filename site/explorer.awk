# the quartz explorer without js: every page as a tree of nested <details>.
#   awk -v current=<slug of this page> -f explorer.awk pages.tsv
# pages.tsv: slug <TAB> title <TAB> original path without .md. like quartz: folders first, then
# natural title order, a folder is named after its index page (else its directory name),
# its first item links to that page, the folders above the current page are open
function esc(s) {
	gsub(/&/, "\\&amp;", s)
	gsub(/</, "\\&lt;", s)
	gsub(/>/, "\\&gt;", s)
	gsub(/"/, "\\&quot;", s)
	return s
}

# lowercase, numbers padded: "2 a" < "10 a" like the collator quartz uses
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

# index = the page of the folder itself: a link is no good inside <summary> (it acts as a button),
# so it is the first item
function emit(parent, index_page,    n, i, j, order, key, node, tmp, open) {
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
	print "<ul>"
	if (index_page != "")
		printf "<li><a href=\"/%s.html\"%s>Index</a></li>\n", index_page, (current == index_page ? " aria-current=\"page\"" : "")
	for (i = 1; i <= n; i++) {
		node = order[i]
		if (node in isdir) {
			open = (index(current "/", node "/") == 1) ? " open" : ""
			printf "<li><details%s><summary>%s</summary>\n", open, esc(display(node))
			emit(node, indexpage[node])
			print "</details></li>"
		} else {
			printf "<li><a href=\"/%s.html\"%s>%s</a></li>\n", pageof[node], (current == pageof[node] ? " aria-current=\"page\"" : ""), esc(display(node))
		}
	}
	print "</ul>"
}

BEGIN { FS = "\t" }
{
	n = split($1, seg, "/")
	# static_files = attachments, not for browsing
	for (i = 1; i <= n; i++) if (seg[i] == "static_files") next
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
		# the index of a folder names + links it, the one in the root is the home link
		if (parent != "") {
			indexpage[parent] = $1
			foldertitle[parent] = $2
		}
	} else {
		node = (parent == "") ? seg[n] : parent "/" seg[n]
		pageof[node] = $1
		name[node] = $2
		addchild(parent, node)
	}
}
END { emit("", "") }
