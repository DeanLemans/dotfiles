# my newest notes, for front page: -v ext=html|gmi -v amount=<n> [-v author=<name>] <notes>
BEGIN { FS = "\t" }
$page_column["source"] != "" || $page_column["created"] == "" || ("/" $page_column["page"]) ~ /\/index$/ { next }
{
	for (i = ++count; i > 1 && created[i - 1] < $page_column["created"]; i--) {
		created[i] = created[i - 1]
		page[i] = page[i - 1]
		title[i] = title[i - 1]
	}
	created[i] = $page_column["created"]
	page[i] = $page_column["page"]
	title[i] = $page_column["title"]
}
END {
	if (!count) exit
	if (count > amount) count = amount
	print ext == "html" ? "<nav class=\"latest h-feed\" aria-labelledby=\"latest-title\">\n<data class=\"p-author\" value=\"" esc(author) "\"></data>\n<h2 class=\"p-name\" id=\"latest-title\">Latest notes</h2>\n<ul>" : "\n## Latest notes\n"
	for (i = 1; i <= count; i++)
		if (ext == "html") print "<li class=\"h-entry\"><a class=\"p-name u-url\" href=\"/" page[i] ".html\">" esc(title[i]) "</a> <time class=\"dt-published\" datetime=\"" created[i] "\">" created[i] "</time></li>"
		else print "=> /" page[i] ".gmi " created[i] " - " title[i]
	if (ext == "html") print "</ul>\n</nav>"
}
