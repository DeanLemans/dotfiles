# extra addresses that send visitor to where note is now: -v dir=<http dir> -v base=<url> <all pages> <properties>
# /id/<uid>.html stays when note gets renamed. alias > <alias>/index.html ∴ works w/ + w/o / at end
function redirect(file, page) {
	print "<!doctype html>\n<html lang=\"en\">\n<meta charset=\"utf-8\">\n<title>" title[page] "</title>" > file
	print "<link rel=\"canonical\" href=\"" base "/" page ".html\">\n<meta http-equiv=\"refresh\" content=\"0; url=/" page ".html\">" > file
	print "<p><a href=\"/" page ".html\">" title[page] "</a></p>\n</html>" > file
	close(file)
}
BEGIN { FS = "\t" }
FILENAME == ARGV[1] {
	page = $page_column["page"]
	title[page] = esc($page_column["title"])
	id = $page_column["id"]
	if (id == "") next
	if (id !~ /^[A-Za-z0-9_-]+$/) stop_build("id of /" page ".html cant be an address: " id)
	if (id in used) stop_build("same id: /" used[id] ".html + /" page ".html")
	used[id] = page
	next
}
$2 == "aliases" {
	amount = split($3, part, ",")
	for (i = 1; i <= amount; i++) {
		alias = slug(part[i])
		gsub(/^\/+|\/+$/, "", alias)
		gsub(/\/\/+/, "/", alias)
		# real page wins
		if (alias == "" || alias in title || (alias "/index") in title) continue
		if (("/" alias "/") ~ /\/\.+\//) stop_build("alias of /" $1 ".html cant be an address: " part[i])
		if ((alias in to) && to[alias] != $1) other[alias] = $1
		else to[alias] = $1
	}
}
END {
	if (failed) exit 1
	for (id in used) redirect(dir "/id/" id ".html", used[id])
	# all at once ∵ shell for each is slow. only a-z 0-9 . _ - / in alias. id: mkdir needs at least 1
	make_dirs = "xargs mkdir -p"
	print "\"" dir "/id\"" | make_dirs
	for (alias in to) if (!(alias in other)) print "\"" dir "/" alias "\"" | make_dirs
	if (close(make_dirs) != 0) stop_build("cant make folders of aliases")
	for (alias in to) {
		if (alias in other) print "same alias, goes nowhere: " alias ": /" to[alias] " + /" other[alias] > "/dev/stderr"
		else redirect(dir "/" alias "/index.html", to[alias])
	}
}
