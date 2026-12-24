# tag pages: -v show=<records|index|notes|links>
# records: <notes> > page record of every tag + of their index
# index: <tag records> <notes> > all tags + how many notes
# notes: -v current=<tag page> -v name=<its title> -v author=<name> <notes> > notes w/ that tag, saved ones last
# links: -v tags=<a,b,> <tag records> > tags of 1 note
function address(tag) { return "tags/" slug(tag) }
function print_record(page, title) {
	record["page"] = record["path"] = page
	record["title"] = title
	# not in explorer, graph, sitemap
	record["unlisted"] = 1
	print_page_record(record)
}
function print_list(items) { if (items != "") print "<ul class=\"folder\">\n" items "</ul>" }

BEGIN {
	FS = "\t"
	if (show !~ /^(records|index|notes|links)$/) stop_build("tags.awk cant show " show)
	if (show == "records") print_record("tags/index", "Tags")
}
(show == "index" || show == "links") && FILENAME == ARGV[1] {
	order[++count] = $page_column["page"]
	title[$page_column["page"]] = $page_column["title"]
	next
}
{
	split("", seen)
	amount = split($page_column["tags"], tag, ",")
	for (i = 1; i <= amount; i++) {
		page = address(tag[i])
		if (tag[i] == "" || page in seen) continue
		seen[page] = 1
		if (!used[page]++ && show == "records") print_record(page, tag[i])
	}
	if (current in seen) {
		saved_one = $page_column["source"] != ""
		# saved ones arent posts of mine ∴ not in h-feed
		item = note_item($page_column["page"], $page_column["title"], $page_column["modified"], $page_column["description"], saved_one ? "" : $page_column["created"])
		if (saved_one) saved = saved item
		else own = own item
	}
}
END {
	if (failed) exit 1
	if (show == "index") {
		for (i = 1; i <= count; i++)
			if (order[i] in used) all = all "<li><a href=\"/" order[i] ".html\">" esc(title[order[i]]) "</a> (" used[order[i]] ")</li>\n"
		print_list(all)
	}
	if (show == "notes") {
		if (own != "") {
			print "<div class=\"h-feed\">\n<data class=\"p-name\" value=\"" esc(name) "\"></data><data class=\"p-author\" value=\"" esc(author) "\"></data>"
			print_list(own)
			print "</div>"
		}
		if (saved != "") print "<h2>Saved from others</h2>"
		print_list(saved)
	}
	if (show == "links") {
		amount = split(tags, tag, ",")
		for (i = 1; i <= amount; i++) {
			if (tag[i] == "") continue
			page = address(tag[i])
			# only unlisted notes have it ∴ no page
			if (page in title) printf "<a class=\"p-category\" rel=\"tag\" href=\"/%s.html\">%s</a> ", page, esc(tag[i])
			else printf "<span class=\"p-category\">%s</span> ", esc(tag[i])
		}
	}
}
