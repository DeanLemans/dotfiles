# published notes > TAB separated: -v content=<dir> <notes.md>...
# 1 page  2 title (else file name)  3 path  4 type  5 category  6 tags ("a,b,")  7 created  8 modified
# 9 description  10 id  11 lang  12 source  13 file  14 unlisted
# pages.tsv = listed ones, field 1-10

function value(key) { return unquote(field[key]) }
function flag(key) { return field[key] ~ /^["']?true["']? *$/ }

function finish(    path, n, part, title, lang) {
	if (file == "" || !flag("publish")) return
	path = substr(file, length(content) + 2)
	sub(/\.md$/, "", path)
	n = split(path, part, "/")
	title = value("title")
	lang = value("lang")
	gsub(/[^A-Za-z-]/, "", lang)
	print slug(path), (title == "" ? part[n] : title), path, value("type"), value("category"), tags, \
		value("created"), value("modified"), value("description"), value("id"), lang, value("source"), file, \
		(flag("unlisted") || ("/" slug(path)) ~ /\/static_files\//)
}

BEGIN { OFS = "\t" }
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
# both yaml forms: `tags: [a, b]` + list of `  - a`
/^tags:/ {
	rest = $0
	sub(/^tags: */, "", rest)
	gsub(/[]["']/, "", rest)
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
