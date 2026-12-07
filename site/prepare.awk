# obsidian note > plain markdown for lowdown. POSIX awk.
#   awk -v ext=html|gmi -v srcdir=<dir of the note below the content root> -v published=<file> \
#       -v assets=<file> [-v labels=<file>] -f prepare.awk note.md   (env SITE_TITLE = the note title)
# drops the frontmatter + the first h1 (title comes from the frontmatter, an h1 repeating it later
# goes too, other h1 become h2: a page has one h1), callouts become a bold
# title line, wikilinks + embeds become text, links to notes get the absolute site path (slug = same
# as build.sh) or just their text when that note does not exist. local images get their site path
# and are appended to the assets file (build.sh copies those files). code (inline + fenced) stays
# as it is. for gmi the links go to the labels file as well (gmi.awk)
function slug(s) {
	s = tolower(s)
	gsub(/ /, "-", s)
	gsub(/[^a-z0-9._\/-]/, "", s)
	return s
}

# relative note link > "/dir/name" (no extension), fragment in `fragment`
function resolve(target,    path, n, parts, i, count, stack, out) {
	fragment = ""
	i = index(target, "#")
	if (i) {
		fragment = substr(target, i)
		target = substr(target, 1, i - 1)
	}
	gsub(/%20/, " ", target)
	path = (substr(target, 1, 1) == "/") ? target : srcdir "/" target
	n = split(path, parts, "/")
	count = 0
	for (i = 1; i <= n; i++) {
		if (parts[i] == "" || parts[i] == ".") continue
		if (parts[i] == "..") { if (count > 0) count--; continue }
		stack[++count] = parts[i]
	}
	out = ""
	for (i = 1; i <= count; i++) out = out "/" stack[i]
	sub(/\.md$/, "", out)
	return slug(out)
}

function isimage(path) {
	return tolower(path) ~ /\.(png|jpe?g|webp|gif|svg|avif)$/
}

function assetpath(target,    key) {
	key = resolve(target)
	print key >> assets
	return key
}

# <img src="..."> in raw html
function srcs(line,    out, start, length_, value) {
	out = ""
	while (match(line, /src="[^"]*"/)) {
		start = RSTART
		length_ = RLENGTH
		value = substr(line, start + 5, length_ - 6)
		out = out substr(line, 1, start - 1)
		if (value !~ /^[a-z][a-z0-9+.-]*:/ && isimage(value))
			out = out "src=\"" assetpath(value) "\""
		else
			out = out substr(line, start, length_)
		line = substr(line, start + length_)
	}
	return out line
}

function label(url, text) {
	if (ext == "gmi") print url "\t" show_code(text) >> labels
}

function convert(link,    image, text, target, url, key) {
	image = (substr(link, 1, 1) == "!")
	if (image) link = substr(link, 2)
	text = substr(link, 2, index(link, "](") - 2)
	target = substr(link, index(link, "](") + 2)
	sub(/\)$/, "", target)
	sub(/^</, "", target)
	sub(/>$/, "", target)
	if (target ~ /^[a-z][a-z0-9+.-]*:/) {
		url = target
		sub(/[ \t]+".*"$/, "", url)
		if (!image) label(url, text)
		return (image ? "!" : "") link
	}
	if (image && target !~ /^[a-z][a-z0-9+.-]*:/ && isimage(target))
		return "![" text "](" assetpath(target) ")"
	if (image || target ~ /^#/) return text
	if (target ~ /\.md(#.*)?$/) {
		key = resolve(target)
		if (key in pages) {
			url = key "." ext
			label(url, text)
			return "[" text "](" url (ext == "html" ? fragment : "") ")"
		}
	}
	return text
}

function rewrite(line,    out, whole) {
	out = ""
	# the target: <anything> or a url with at most one level of ( ) in it
	while (match(line, /!?\[[^][]*\]\((<[^>]*>|([^()]|\([^()]*\))*)\)/)) {
		whole = substr(line, RSTART, RLENGTH)
		out = out substr(line, 1, RSTART - 1) convert(whole)
		line = substr(line, RSTART + RLENGTH)
	}
	return out line
}

# [[title]] [[page|title]] ![[embed]]
function wikilinks(line,    out, inner, bar, start) {
	out = ""
	while (match(line, /!?\[\[[^]]*\]\]/)) {
		start = RSTART
		inner = substr(line, RSTART, RLENGTH)
		out = out substr(line, 1, start - 1)
		line = substr(line, start + RLENGTH)
		if (substr(inner, 1, 1) == "!") continue
		inner = substr(inner, 3, length(inner) - 4)
		bar = index(inner, "|")
		out = out (bar ? substr(inner, bar + 1) : inner)
	}
	return out line
}

# `code` is not markdown: swapped for a marker while links are rewritten. a run of n backticks
# is closed by the next run of exactly n
function hide_code(line,    out, ticks, offset, end) {
	codes = 0
	out = ""
	while (match(line, /`+/)) {
		ticks = RLENGTH
		out = out substr(line, 1, RSTART - 1)
		line = substr(line, RSTART)
		offset = ticks
		end = 0
		while (!end && match(substr(line, offset + 1), /`+/)) {
			if (RLENGTH == ticks) end = offset + RSTART + ticks - 1
			offset += RSTART + RLENGTH - 1
		}
		if (!end) {
			out = out substr(line, 1, ticks)
			line = substr(line, ticks + 1)
			continue
		}
		code[++codes] = substr(line, 1, end)
		out = out "\001" codes "\001"
		line = substr(line, end + 1)
	}
	return out line
}

function show_code(line,    i, at) {
	for (i = 1; i <= codes; i++)
		if ((at = index(line, "\001" i "\001")))
			line = substr(line, 1, at - 1) code[i] substr(line, at + length(i "") + 2)
	return line
}

BEGIN {
	while ((getline page < published) > 0) pages[page] = 1
}

NR == 1 && $0 == "---" { frontmatter = 1; next }
frontmatter { if ($0 == "---") frontmatter = 0; next }

# fenced code, also indented (in lists) or quoted (in callouts)
{
	bare = $0
	sub(/^[ \t>]*/, "", bare)
	# the quote ended ∴ its code block did too
	if (fence != "" && quoted_fence && $0 !~ /^[ \t]*>/) fence = ""
	if (fence != "") {
		sub(/[ \t]+$/, "", bare)
		if (index(bare, fence) == 1) {
			gsub(substr(fence, 1, 1), "", bare)
			if (bare == "") fence = ""
		}
		print
		next
	}
	# ```x``` on one line is inline code, not a fence
	if (match(bare, /^(```+|~~~+)/) && !(bare ~ /^`/ && substr(bare, RLENGTH + 1) ~ /`/)) {
		fence = substr(bare, 1, RLENGTH)
		quoted_fence = ($0 ~ /^[ \t]*>/)
		print
		next
	}
}

# gemtext has no html
ext == "gmi" && $0 ~ /^[ \t]*<\/?[A-Za-z!]/ { next }

!seen && $0 ~ /^[ \t]*$/ { next }
!seen { seen = 1; if ($0 ~ /^# /) next }

{
	if ($0 ~ /^#([ \t]|$)/) {
		heading = $0
		sub(/^#[ \t]*/, "", heading)
		if (heading == "" || tolower(heading) == tolower(ENVIRON["SITE_TITLE"])) next
		$0 = "#" $0
	}
	line = rewrite(wikilinks(hide_code($0)))
	if (ext == "html") line = srcs(line)
	line = show_code(line)
	if (match(line, /^> *\[![A-Za-z]+\][+-]?/)) {
		head = substr(line, RSTART, RLENGTH)
		title = substr(line, RLENGTH + 1)
		sub(/^ +/, "", title)
		type = head
		sub(/^> *\[!/, "", type)
		sub(/\].*/, "", type)
		if (title == "") title = toupper(substr(type, 1, 1)) substr(type, 2)
		print "> **" title "**"
		print ">"
		next
	}
	print line
}
