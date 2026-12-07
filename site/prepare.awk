# obsidian note > plain markdown for lowdown. POSIX awk, w/ lib.awk
#   awk -v ext=html|gmi -v srcdir=<dir of the note below the content root> -v published=<file> \
#       -v assets=<file> [-v labels=<file>] [-v links=<file> -v from=</page>] [-v embeds=<file>]
#       [-v refs=<file>] [-v card=1] -f lib.awk -f prepare.awk note.md   (env SITE_TITLE = the note title)
# drops the frontmatter + the first h1 (title comes from the frontmatter, an h1 repeating it later
# goes too, other h1 become h2: a page has one h1), callouts become a bold
# title line, %% comments are dropped, wikilinks become text, links to notes, bases + canvases get
# the absolute site path
# or just their text when that note does not exist. local images get their site path
# and are appended to the assets file (build.sh copies those files). code (inline + fenced) stays
# as it is. for gmi the links go to the labels file as well (gmi.awk). links = where the note
# links to, for the graph (graph-edges.awk)
# an embed of a note, base or canvas alone on its line becomes the mark zzembed<n>zz + a line
# `n TAB page` in the embeds file (build.sh renders it, fill.awk puts it there). refs = the bases +
# canvases used. card = a canvas card: no frontmatter, its first h1 stays
# obsidian heading link > the id lowdown gives that heading. a block link (#^id) has none
function anchor(heading) {
	if (heading ~ /^#\^/) return ""
	heading = tolower(substr(heading, 2))
	gsub(/%[0-9a-f][0-9a-f]/, " ", heading)
	gsub(/[^a-z0-9._-]+/, "-", heading)
	gsub(/^-+|-+$/, "", heading)
	return heading == "" ? "" : "#" heading
}

# relative note link > "/dir/name" (no extension), fragment in `fragment`
function resolve(target,    path, n, parts, i, count, stack, out) {
	fragment = ""
	i = index(target, "#")
	if (i) {
		fragment = anchor(substr(target, i))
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

function isdocument(path) {
	return path ~ /\.(base|canvas)$/
}

# a wikilink name > the published page w/ that path or file name, shortest first
function find(name,    page, best) {
	name = slug(name)
	sub(/\.md$/, "", name)
	if (name == "") return ""
	for (page in pages) {
		if (substr(page, length(page) - length(name)) != "/" name) continue
		if (best == "" || length(page) < length(best) || (length(page) == length(best) && page < best)) best = page
	}
	return best
}

function use(key) {
	if (links != "") print from "\t" key >> links
	if (refs != "" && isdocument(key)) print key >> refs
}

# the page an embed line shows, "" when the line is something else
function embedded(line,    target, bar) {
	if (line ~ /^!\[\[[^]]*\]\]$/) {
		target = substr(line, 4, length(line) - 5)
		bar = index(target, "|")
		if (bar) target = substr(target, 1, bar - 1)
		sub(/#.*/, "", target)
		return find(target)
	}
	if (line !~ /^!\[[^][]*\]\((<[^>]*>|[^()]*)\)$/) return ""
	target = substr(line, index(line, "](") + 2)
	sub(/\)$/, "", target)
	sub(/^</, "", target)
	sub(/>$/, "", target)
	if (target ~ /^[a-z][a-z0-9+.-]*:/ || target !~ /\.(md|base|canvas)(#.*)?$/) return ""
	target = resolve(target)
	return (target in pages) ? target : ""
}

# drops %% ... %%, also over several lines
function uncomment(line,    out, at) {
	out = ""
	while ((at = index(line, "%%"))) {
		if (!comment) out = out substr(line, 1, at - 1)
		comment = !comment
		line = substr(line, at + 2)
	}
	return comment ? out : out line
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
	# a link into someones own disk works for no visitor
	if (target ~ /^file:/) return text
	if (target ~ /^[a-z][a-z0-9+.-]*:/) {
		url = target
		sub(/[ \t]+".*"$/, "", url)
		if (!image) label(url, text)
		return (image ? "!" : "") link
	}
	if (image && target !~ /^[a-z][a-z0-9+.-]*:/ && isimage(target))
		return "![" text "](" assetpath(target) ")"
	if (target ~ /^#/) return text
	if (target ~ /\.(md|base|canvas)(#.*)?$/) {
		key = resolve(target)
		if (key in pages) {
			use(key)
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
function wikilinks(line,    out, inner, bar, start, name, key) {
	out = ""
	while (match(line, /!?\[\[[^]]*\]\]/)) {
		start = RSTART
		inner = substr(line, RSTART, RLENGTH)
		out = out substr(line, 1, start - 1)
		line = substr(line, start + RLENGTH)
		if (substr(inner, 1, 1) == "!") continue
		inner = substr(inner, 3, length(inner) - 4)
		bar = index(inner, "|")
		name = bar ? substr(inner, 1, bar - 1) : inner
		sub(/#.*/, "", name)
		if (links != "" && (key = find(name)) != "") print from "\t" key >> links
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

NR == 1 && $0 == "---" && !card { frontmatter = 1; next }
frontmatter { if ($0 == "---") frontmatter = 0; next }

# inside a comment nothing is markdown, up to the closing %%
comment {
	at = index($0, "%%")
	if (!at) next
	comment = 0
	$0 = substr($0, at + 2)
	if ($0 ~ /^[ \t]*$/) next
}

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
!seen { seen = 1; if ($0 ~ /^# / && !card) next }

{
	if ($0 ~ /^#([ \t]|$)/) {
		heading = $0
		sub(/^#[ \t]*/, "", heading)
		if (heading == "" || tolower(heading) == tolower(ENVIRON["SITE_TITLE"])) next
		$0 = "#" $0
	}
	line = uncomment(hide_code($0))
	if (line ~ /^[ \t]*$/ && $0 !~ /^[ \t]*$/) next
	if (embeds != "") {
		match(line, /^[ \t>]*/)
		prefix = substr(line, 1, RLENGTH)
		rest = substr(line, RLENGTH + 1)
		sub(/[ \t]+$/, "", rest)
		key = embedded(rest)
		if (key != "") {
			use(key)
			print ++embed "\t" key >> embeds
			# a paragraph of its own, inside the same quote or list
			blank = prefix
			sub(/[ \t]+$/, "", blank)
			print blank
			print prefix "zzembed" embed "zz"
			print blank
			next
		}
	}
	line = rewrite(wikilinks(line))
	# lowdown reads `[9] ([text](url))` as a link despite the space
	gsub(/\] \(\[/, "] \\([", line)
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
