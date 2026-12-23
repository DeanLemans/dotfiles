# graph as links, for screen readers + no js: [-v current=<page>] pages.tsv edges
function link(page) { return "<a href=\"/" page ".html\">" esc(title[page]) "</a>" }
BEGIN { FS = "\t" }
FILENAME == ARGV[1] {
	order[++count] = $page_column["page"]
	title[$page_column["page"]] = $page_column["title"]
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
