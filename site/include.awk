# puts files where marks are: -v dir=<dir> [-v template=1]
# body: embed_mark(n) > <dir>/embed<n>
# template: line @name@ > <dir>/name.html, other @marks@ from env
# missing file stops build
function include(file,    part) {
	require_file(file)
	while ((getline part < file) > 0) print part
	close(file)
}
function replace(line, mark, text,    out, at) {
	out = ""
	while ((at = index(line, mark))) {
		out = out substr(line, 1, at - 1) text
		line = substr(line, at + length(mark))
	}
	return out line
}
template && /^@[a-z]+@$/ {
	include(dir "/" substr($0, 2, length($0) - 2) ".html")
	next
}
template {
	line = replace($0, "@lang@", ENVIRON["PAGE_LANG"])
	line = replace(line, "@title@", ENVIRON["PAGE_TITLE"])
	line = replace(line, "@url@", ENVIRON["PAGE_URL"])
	line = replace(line, "@base@", ENVIRON["BASE_URL"])
	line = replace(line, "@share@", ENVIRON["SHARE_IMAGE"])
	line = replace(line, "@count@", ENVIRON["NOTE_COUNT"])
	line = replace(line, "@version@", ENVIRON["VERSION"])
	print replace(line, "@sitename@", ENVIRON["SITE_NAME"])
	next
}
{
	number = read_embed_mark($0)
	if (number == "") print
	else include(dir "/embed" number)
}
