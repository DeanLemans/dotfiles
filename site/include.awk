# puts files where marks are: -v dir=<dir> [-v template=1]
# body: zzembed<n>zz > <dir>/embed<n>
# template: line @name@ > <dir>/name.html (∅ when missing), other @marks@ from env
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
	line = replace(line, "@url@", ENVIRON["PAGE_URL"])
	print replace(line, "@sitename@", ENVIRON["SITE_NAME"])
	next
}
match($0, /zzembed[0-9]+zz/) {
	include(dir "/embed" substr($0, RSTART + 7, RLENGTH - 9))
	next
}
{ print }
