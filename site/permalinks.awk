# address w/ UID that stays when note gets renamed, sends visitor to where note is now: -v dir=<dir> -v base=<url> <all pages>
BEGIN { FS = "\t" }
$page_column["id"] != "" {
	id = $page_column["id"]
	page = "/" $page_column["page"] ".html"
	if (id !~ /^[A-Za-z0-9_-]+$/) stop_build("id of " page " cant be an address: " id)
	if (id in used) stop_build("same id: " used[id] " + " page)
	used[id] = page
	title = esc($page_column["title"])
	file = dir "/" id ".html"
	print "<!doctype html>\n<html lang=\"en\">\n<meta charset=\"utf-8\">\n<title>" title "</title>" > file
	print "<link rel=\"canonical\" href=\"" base page "\">\n<meta http-equiv=\"refresh\" content=\"0; url=" page "\">" > file
	print "<p><a href=\"" page "\">" title "</a></p>\n</html>" > file
	close(file)
}
