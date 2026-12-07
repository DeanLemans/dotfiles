# reads every note once, only those w/ `publish: true` (also "true") come out
#   awk -v content=<dir> -v sep=<field separator> -v notes=<file> -v published=<file> \
#       -v sources=<file> -v pages=<file> -f lib.awk -f frontmatter.awk <notes.md>...
# notes     file page path title type category tags created modified description id lang unlisted
#           (sep between them, not a tab: sh read would join empty fields)
# published /page          sources  /page TAB file TAB title
# pages     page TAB title (else file name) TAB path TAB type category tags created modified
#           description id, w/o unlisted + static_files: the explorer, graph + bases

# yaml quotes removed ('it''s' > it's)
function value(key,    s) {
	s = field[key]
	if (s ~ /^'.*'$/) {
		s = substr(s, 2, length(s) - 2)
		gsub(/''/, "'", s)
		return s
	}
	if (s ~ /^".*"$/) s = substr(s, 2, length(s) - 2)
	gsub(/\\"/, "\"", s)
	return s
}

function flag(key) { return field[key] ~ /^["']?true["']? *$/ }

function finish(    path, page, n, part, title, lang, line) {
	if (file == "" || !flag("publish")) return
	path = substr(file, length(content) + 2)
	sub(/\.md$/, "", path)
	page = slug(path)
	title = value("title")
	lang = value("lang")
	gsub(/[^A-Za-z-]/, "", lang)
	line = file sep page sep path sep title sep value("type") sep value("category") sep tags
	line = line sep value("created") sep value("modified") sep value("description") sep value("id")
	print line sep (lang == "" ? "en" : lang) sep flag("unlisted") >> notes
	print "/" page >> published
	print "/" page "\t" file "\t" title >> sources
	if (flag("unlisted") || ("/" page) ~ /\/static_files\//) return
	n = split(path, part, "/")
	line = page "\t" (title == "" ? part[n] : title) "\t" path "\t" value("type") "\t" value("category")
	line = line "\t" tags "\t" value("created") "\t" value("modified") "\t" value("description") "\t" value("id")
	print line >> pages
}

FNR == 1 {
	finish()
	file = FILENAME
	split("", field)
	tags = ""
	intags = 0
	inside = ($0 == "---")
	next
}
!inside { next }
/^---$/ { inside = 0; next }
# tags: both yaml forms, `tags: [a, b]` and a list of `  - a`. kept as "a,b,"
/^tags:/ {
	rest = $0
	sub(/^tags: */, "", rest)
	gsub(/[\[\]"']/, "", rest)
	n = split(rest, part, / *, */)
	for (i = 1; i <= n; i++) if (part[i] != "") tags = tags part[i] ","
	intags = 1
	next
}
intags && /^[ \t]*- / {
	rest = $0
	sub(/^[ \t]*- */, "", rest)
	gsub(/["']/, "", rest)
	tags = tags rest ","
	next
}
{ intags = 0 }
/^[A-Za-z_-]+:/ {
	key = substr($0, 1, index($0, ":") - 1)
	if (!(key in field)) {
		rest = $0
		sub(/^[^:]*: */, "", rest)
		field[key] = rest
	}
}
END { finish() }
