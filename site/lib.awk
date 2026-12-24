# loaded before every script here by run_awk in build.sh

# END still runs after exit ∴ check `failed` there
function stop_build(why) {
	print why > "/dev/stderr"
	failed = 1
	exit 1
}

# getline reads missing file as empty one
function require_file(path,    line) {
	if ((getline line < path) < 0) stop_build("cant read " path)
	close(path)
}

# columns of a page list, use as $page_column["title"]. same order in lib.jq + read_page_record of build.sh
# title = else file name, tags = "a,b,", lang = "nl,en" main one first, unlisted = 1/0, author = "a, b"
BEGIN { name_page_columns("page title path type category tags created modified description id lang source file unlisted author") }
function name_page_columns(names,    i) {
	page_columns = split(names, page_column_name, " ")
	for (i = 1; i <= page_columns; i++) page_column[page_column_name[i]] = i
}
function print_page_record(record,    i) {
	for (i = 1; i <= page_columns; i++) printf "%s%s", record[page_column_name[i]], (i < page_columns ? "\t" : "\n")
}

function is_url(address) { return address ~ /^[a-z][a-z0-9+.-]*:/ }
# what nginx has a type for (mime.types + site.scm)
function is_media(path) { return tolower(path) ~ /\.(pdf|mp4|webm|ogv|mp3|ogg|flac)$/ }
# lib.jq has the same
function is_image(path) { return tolower(path) ~ /\.(png|jpe?g|webp|gif|svg|avif)$/ }

# marks = words lowdown leaves alone. prepare.awk writes them, include.awk + callouts.awk read them
function embed_mark(number) { return "zzembed" number "zz" }
# "" when line has none
function read_embed_mark(line) {
	if (!match(line, /zzembed[0-9]+zz/)) return ""
	line = substr(line, RSTART, RLENGTH)
	gsub(/[^0-9]/, "", line)
	return line
}
function callout_mark(fold, type, title) { return "zzfold" fold "zz" type "zz" title }
# fills mark: fold (open/shut/none), type, title. returns 0 when line has none
function read_callout_mark(line, mark) {
	if (line !~ /^<p>zzfold(open|shut|none)zz[a-z]+zz.*<\/p>$/) return 0
	gsub(/^<p>zzfold|<\/p>$/, "", line)
	mark["fold"] = substr(line, 1, index(line, "zz") - 1)
	line = substr(line, length(mark["fold"] "zz") + 1)
	mark["type"] = substr(line, 1, index(line, "zz") - 1)
	mark["title"] = substr(line, length(mark["type"] "zz") + 1)
	return 1
}

# [!nl] = text in other language ≠ callout
function is_language(type) { return type ~ /^[a-z][a-z]$/ }

# name > address, lib.jq has the same
function slug(s) {
	s = tolower(s)
	gsub(/ /, "-", s)
	gsub(/[^a-z0-9._\/-]/, "", s)
	return s
}

# 'it''s' > it's
function unquote(s) {
	if (s ~ /^'.*'$/) {
		s = substr(s, 2, length(s) - 2)
		gsub(/''/, "'", s)
	} else if (s ~ /^".*"$/) {
		s = substr(s, 2, length(s) - 2)
		gsub(/\\"/, "\"", s)
	}
	return s
}

function esc(s) {
	gsub(/&/, "\\&amp;", s)
	gsub(/</, "\\&lt;", s)
	gsub(/>/, "\\&gt;", s)
	gsub(/"/, "\\&quot;", s)
	return s
}

# lowdown escapes code blocks
function unescape(s,    out, name, code) {
	out = ""
	while (match(s, /&(#[0-9]+|lt|gt|quot|amp);/)) {
		out = out substr(s, 1, RSTART - 1)
		name = substr(s, RSTART + 1, RLENGTH - 2)
		s = substr(s, RSTART + RLENGTH)
		if (name == "lt") out = out "<"
		else if (name == "gt") out = out ">"
		else if (name == "quot") out = out "\""
		else if (name == "amp") out = out "&"
		else {
			code = substr(name, 2) + 0
			out = out (code < 128 ? sprintf("%c", code) : "&#" code ";")
		}
	}
	return out s
}

# note in list of folder + tag pages, unlisted index has no page. published = also item of h-feed
function note_item(page, text, modified, about, published) {
	text = esc(text)
	if (page != "") text = "<a class=\"p-name u-url\" href=\"/" page ".html\">" text "</a>"
	if (modified != "") text = text " <time class=\"dt-updated\" datetime=\"" modified "\">" modified "</time>"
	if (about != "") text = text "<p class=\"p-summary\">" esc(about) "</p>"
	if (published == "") return "<li>" text "</li>\n"
	return "<li class=\"h-entry\"><data class=\"dt-published\" value=\"" published "\"></data>" text "</li>\n"
}
