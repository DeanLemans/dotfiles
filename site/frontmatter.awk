# published notes > page records (lib.awk): -v content=<dir> [-v properties=<file>] <notes.md>...
# properties: page  property  value  1 = list ("a,b,"), all of them for bases.awk

function value(key) { return unquote(field[key]) }
# both yaml forms: `tags: [a, b]` + list of `  - a` > "a,b,"
function items(key,    rest, n, i, part, all) {
	if (list[key] != "") return list[key]
	rest = field[key]
	gsub(/[]["']/, "", rest)
	n = split(rest, part, / *, */)
	for (i = 1; i <= n; i++) if (part[i] != "") all = all part[i] ","
	return all
}
function joined(key,    all) {
	all = items(key)
	sub(/,$/, "", all)
	gsub(/,/, ", ", all)
	return all
}
function flag(key) { return field[key] ~ /^["']?true["']? *$/ }

function finish(    path, name, part, record, key, many) {
	if (file == "" || !flag("publish")) return
	path = substr(file, length(content) + 2)
	sub(/\.md$/, "", path)
	name = path
	sub(/.*\//, "", name)
	split("type category created modified description id lang source", part, " ")
	for (key in part) record[part[key]] = value(part[key])
	record["page"] = slug(path)
	record["title"] = value("title") == "" ? name : value("title")
	record["path"] = path
	record["tags"] = items("tags")
	record["lang"] = joined("lang")
	gsub(/ /, "", record["lang"])
	if (record["lang"] != "" && record["lang"] !~ /^[a-z][a-z](-[A-Z][A-Z])?(,[a-z][a-z](-[A-Z][A-Z])?)*$/)
		stop_build("lang of " path " has to look like nl or [nl, en]: " record["lang"])
	record["file"] = file
	record["unlisted"] = (flag("unlisted") || ("/" slug(path)) ~ /\/static_files\//)
	record["author"] = joined("author")
	print_page_record(record)
	if (properties != "")
		for (key in field) {
			many = (list[key] != "" || field[key] ~ /^\[/)
			print slug(path), key, (many ? items(key) : value(key)), many >> properties
		}
}

BEGIN { OFS = "\t" }
FNR == 1 {
	finish()
	file = FILENAME
	split("", field)
	split("", list)
	in_list = ""
	inside = ($0 == "---")
	next
}
!inside { next }
/^---$/ { inside = 0; next }
in_list != "" && /^[ \t]*- / {
	rest = $0
	sub(/^[ \t]*- */, "", rest)
	gsub(/[]["']/, "", rest)
	# , splits list ∴ low quote that looks like it
	gsub(/,/, "‚", rest)
	list[in_list] = list[in_list] rest ","
	next
}
{ in_list = "" }
/^[A-Za-z_-]+:/ {
	key = substr($0, 1, index($0, ":") - 1)
	if (!(key in field)) {
		rest = $0
		sub(/^[^:]*: */, "", rest)
		field[key] = rest
		in_list = key
	}
}
END { if (!failed) finish() }
