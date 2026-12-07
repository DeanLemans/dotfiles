# the graph as links, for screen readers + no javascript
#   awk -v current=<slug> -f lib.awk -f graph-list.awk pages.tsv edges    notes linked from or to that page
#   awk -f lib.awk -f graph-list.awk pages.tsv edges                      every page w/ what it links to
# no output when there is nothing to link
function link(page) { return "<a href=\"/" page ".html\">" esc(title[page]) "</a>" }
BEGIN { FS = "\t" }
FILENAME == ARGV[1] {
	order[++count] = $1
	title[$1] = $2
	next
}
{
	edge[$1, $2] = 1
	outgoing[$1] = 1
}
END {
	for (i = 1; i <= count; i++) {
		page = order[i]
		if (current != "") {
			if (!((current, page) in edge) && !((page, current) in edge)) continue
			item = link(page)
		} else {
			if (!(page in outgoing)) continue
			item = link(page) "<ul>"
			for (j = 1; j <= count; j++)
				if ((page, order[j]) in edge) item = item "<li>" link(order[j]) "</li>"
			item = item "</ul>"
		}
		if (!open++) print "<ul>"
		print "<li>" item "</li>"
	}
	if (open) print "</ul>"
}
