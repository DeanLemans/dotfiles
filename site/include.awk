# puts files where marks are
#   awk -v dir=<dir> -f include.awk body           a line w/ zzembed<n>zz (prepare.awk) becomes
#                                                  <dir>/embed<n>
#   awk -v dir=<dir> -v template=1 -f include.awk page.html
#       a line that is only @name@ becomes <dir>/name.html (nothing when there is none), @lang@
#       @title@ @sitename@ inside a line come from the env (PAGE_LANG, PAGE_TITLE, SITE_NAME)
function include(file,    part) {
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
	print replace(line, "@sitename@", ENVIRON["SITE_NAME"])
	next
}
match($0, /zzembed[0-9]+zz/) {
	include(dir "/embed" substr($0, RSTART + 7, RLENGTH - 9))
	next
}
{ print }
