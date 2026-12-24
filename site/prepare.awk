# obsidian note > plain markdown for lowdown: note.md, env SITE_TITLE = note title
# -v ext=html|gmi -v srcdir=<note dir below content> -v published=<all pages>
# out: -v assets=<images> -v labels=<link texts, gmi.awk> -v links=<edges> -v from=</page> -v embeds=<n TAB page> -v refs=<bases + canvases>
# -v lost=<links + embeds page wont show> needs -v vault=<addresses of all files>, unpublished ones are left out on purpose
# -v card=1: canvas card ∴ no frontmatter, first h1 stays

# obsidian heading link > id lowdown gives heading. block link (#^id) has none
function heading_anchor(heading) {
	if (heading ~ /^#\^/) return ""
	heading = tolower(substr(heading, 2))
	gsub(/%[0-9a-f][0-9a-f]/, " ", heading)
	gsub(/[^a-z0-9._-]+/, "-", heading)
	gsub(/^-+|-+$/, "", heading)
	return heading == "" ? "" : "#" heading
}

# relative link > "/dir/name", sets `fragment`
function resolve_address(target,    path, n, parts, i, count, stack, out) {
	fragment = ""
	i = index(target, "#")
	if (i) {
		fragment = heading_anchor(substr(target, i))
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

function record_file(target,    key) {
	key = resolve_address(target)
	print key >> assets
	return key
}

function convert_image_sources(line,    out, start, length_, value) {
	out = ""
	while (match(line, /src="[^"]*"/)) {
		start = RSTART
		length_ = RLENGTH
		value = substr(line, start + 5, length_ - 6)
		out = out substr(line, 1, start - 1)
		if (!is_url(value) && (is_image(value) || is_media(value)))
			out = out "src=\"" record_file(value) "\""
		else
			out = out substr(line, start, length_)
		line = substr(line, start + length_)
	}
	return out line
}

function is_document(path) {
	return path ~ /\.(base|canvas)$/
}

# "folder/note" > its address, shortest path wins
function find_page_by_name(name, candidates,    page, best) {
	name = slug(name)
	sub(/\.md$/, "", name)
	if (name == "") return ""
	for (page in candidates) {
		if (substr(page, length(page) - length(name)) != "/" name) continue
		if (best == "" || length(page) < length(best) || (length(page) == length(best) && page < best)) best = page
	}
	return best
}

function report_lost(why, what) {
	if (lost != "") print from ": " why ": " what >> lost
}

function record_link(key) {
	if (links != "") print from "\t" key >> links
	if (refs != "" && is_document(key)) print key >> refs
}

function get_link_target(link) {
	link = substr(link, index(link, "](") + 2)
	sub(/\)$/, "", link)
	sub(/^</, "", link)
	sub(/>$/, "", link)
	return link
}

# "" when line ≠ embed
function get_embedded_page(line,    target, bar) {
	if (line ~ /^!\[\[[^]]*\]\]$/) {
		target = substr(line, 4, length(line) - 5)
		bar = index(target, "|")
		if (bar) target = substr(target, 1, bar - 1)
		sub(/#.*/, "", target)
		return find_page_by_name(target, pages)
	}
	if (line !~ /^!\[[^][]*\]\((<[^>]*>|[^()]*)\)$/) return ""
	target = get_link_target(line)
	if (is_url(target) || target !~ /\.(md|base|canvas)(#.*)?$/) return ""
	target = resolve_address(target)
	return (target in pages) ? target : ""
}

# comment can span lines
function remove_comments(line,    out, at) {
	out = ""
	while ((at = index(line, "%%"))) {
		if (!in_comment) out = out substr(line, 1, at - 1)
		in_comment = !in_comment
		line = substr(line, at + 2)
	}
	return in_comment ? out : out line
}

function record_link_text(url, text) {
	if (ext == "gmi") print url "\t" show_code(text) >> labels
}

# obsidian size > lowdown size: ![alt|288] or ![288] > ![alt](target =288x). gemtext has no sizes
function sized_image(text, url, title,    size) {
	if (match(text, /(^|\\?\|)[0-9]+(x[0-9]+)?$/)) {
		size = substr(text, RSTART)
		text = substr(text, 1, RSTART - 1)
		gsub(/[\\|]/, "", size)
		size = ext == "html" ? " =" size (size ~ /x/ ? "" : "x") : ""
	}
	# lowdown glues gemtext links w/o text together
	if (ext == "gmi" && text == "") text = "image"
	return "![" text "](" url size title ")"
}

function without_fragment(target) { sub(/#.*/, "", target); return target }
# player or pdf on page, link for browsers that cant + for gemtext
function media(text, url,    link) {
	if (text == "") text = last_part(url)
	record_link_text(url, text)
	if (ext == "gmi") return "[" text "](" url ")"
	link = "<a href=\"" url "\">" esc(text) "</a>"
	if (url ~ /\.pdf$/) return "<object class=\"pdf\" type=\"application/pdf\" data=\"" url "\">" link "</object> " link
	if (url ~ /\.(mp3|ogg|flac)$/) return "<audio controls preload=\"none\" src=\"" url "\" aria-label=\"" esc(text) "\"></audio>"
	return "<video controls preload=\"metadata\" src=\"" url "\" aria-label=\"" esc(text) "\"></video>"
}
function last_part(path) { sub(/^.*\//, "", path); return path }

function convert_link(link,    image, text, target, url, key) {
	image = (substr(link, 1, 1) == "!")
	if (image) link = substr(link, 2)
	text = substr(link, 2, index(link, "](") - 2)
	target = get_link_target(link)
	# link into someones own disk
	if (target ~ /^file:/) return text
	if (is_url(target)) {
		url = target
		sub(/[ \t]+".*"$/, "", url)
		if (image) return sized_image(text, url, substr(target, length(url) + 1))
		record_link_text(url, text)
		return link
	}
	if (image && is_image(target))
		return sized_image(text, record_file(target))
	if (image && is_media(without_fragment(target))) return media(text, record_file(target))
	if (target ~ /^#/) return text
	if (target ~ /\.(md|base|canvas)(#.*)?$/) {
		key = resolve_address(target)
		if (key in pages) {
			record_link(key)
			url = key "." ext
			record_link_text(url, text)
			return "[" text "](" url (ext == "html" ? fragment : "") ")"
		}
		if (!(key in vault_files)) report_lost("no such file", target)
	}
	return text
}

function convert_links(line,    out, whole) {
	out = ""
	# target: <anything>/url w/ max 1 level of ( )
	while (match(line, /!?\[[^][]*\]\((<[^>]*>|([^()]|\([^()]*\))*)\)/)) {
		whole = substr(line, RSTART, RLENGTH)
		out = out substr(line, 1, RSTART - 1)
		# before convert_link ∵ it overwrites RSTART
		line = substr(line, RSTART + RLENGTH)
		out = out convert_link(whole)
	}
	return out line
}

# ![[x]] that get_embedded_page didnt take
function report_lost_embed(embed,    name, key) {
	name = substr(embed, 4, length(embed) - 5)
	sub(/[|#].*/, "", name)
	key = find_page_by_name(name, vault_files)
	if (key == "") report_lost("no such file", embed)
	else if (is_image(key) || is_media(key)) report_lost("needs ![text](path)", embed)
	else if (key in pages) report_lost("embed needs its own line", embed)
}

# > markdown link, convert_links does the rest
function convert_wikilinks(line,    out, inner, bar, start, name, key, heading) {
	out = ""
	while (match(line, /!?\[\[[^]]*\]\]/)) {
		start = RSTART
		inner = substr(line, RSTART, RLENGTH)
		out = out substr(line, 1, start - 1)
		line = substr(line, start + RLENGTH)
		if (substr(inner, 1, 1) == "!") {
			report_lost_embed(inner)
			continue
		}
		inner = substr(inner, 3, length(inner) - 4)
		bar = index(inner, "|")
		name = bar ? substr(inner, 1, bar - 1) : inner
		# \| in tables
		sub(/\\$/, "", name)
		heading = index(name, "#") ? substr(name, index(name, "#")) : ""
		gsub(/[<>]/, "", heading)
		sub(/#.*/, "", name)
		inner = bar ? substr(inner, bar + 1) : inner
		key = find_page_by_name(name, pages)
		out = out (key == "" ? inner : "[" inner "](<" key (is_document(key) ? "" : ".md") heading ">)")
	}
	return out line
}

# code ≠ markdown ∴ marker while links are rewritten. n backticks close at next run of exactly n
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
	require_file(published)
	while ((getline page < published) > 0) {
		sub(/\t.*/, "", page)
		pages["/" page] = 1
	}
	if (lost != "") {
		require_file(vault)
		while ((getline file < vault) > 0) {
			sub(/\.md$/, "", file)
			vault_files[file] = 1
		}
	}
}

NR == 1 && $0 == "---" && !card { in_frontmatter = 1; next }
in_frontmatter { if ($0 == "---") in_frontmatter = 0; next }

# gemtext cant say language ∴ [!nl] is normal text there
in_language { in_language = sub(/^> ?/, "") }

in_comment {
	at = index($0, "%%")
	if (!at) next
	in_comment = 0
	$0 = substr($0, at + 2)
	if ($0 ~ /^[ \t]*$/) next
}

{
	was_blank = is_blank
	is_blank = ($0 ~ /^[ \t]*$/)
}

# also indented (lists)/quoted (callouts)
{
	bare = $0
	sub(/^[ \t>]*/, "", bare)
	# quote ended ∴ its code block too
	if (fence != "" && quoted_fence && $0 !~ /^[ \t]*>/) fence = ""
	if (fence != "") {
		sub(/[ \t]+$/, "", bare)
		if (index(bare, fence) == 1) {
			gsub(substr(fence, 1, 1), "", bare)
			if (bare == "") fence = ""
		}
		if (!is_query) print
		next
	}
	# ```x``` on 1 line = inline code
	if (match(bare, /^(```+|~~~+)/) && !(bare ~ /^`/ && substr(bare, RLENGTH + 1) ~ /`/)) {
		fence = substr(bare, 1, RLENGTH)
		quoted_fence = ($0 ~ /^[ \t]*>/)
		# only obsidian can answer it
		is_query = (substr(bare, RLENGTH + 1) ~ /^[ \t]*tasks[ \t]*$/)
		if (!is_query) print
		next
	}
}

# html tag over more lines > 1 line ∵ lowdown needs name + first attribute on same line
/^[ \t]*<[A-Za-z][A-Za-z0-9-]*([ \t][^>]*)?$/ {
	while ($0 !~ />/ && (getline more) > 0) {
		sub(/^[ \t]+/, "", more)
		if (more == "") {
			$0 = $0 "\n"
			break
		}
		$0 = $0 " " more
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
	# lowdown joins quotes w/ only empty line between
	if (ext == "html" && was_blank && $0 ~ /^>/) print "<!-- -->\n"
	line = remove_comments(hide_code($0))
	if (line ~ /^[ \t]*$/ && $0 !~ /^[ \t]*$/) next
	if (embeds != "") {
		match(line, /^[ \t>]*/)
		prefix = substr(line, 1, RLENGTH)
		rest = substr(line, RLENGTH + 1)
		sub(/[ \t]+$/, "", rest)
		key = get_embedded_page(rest)
		if (key != "") {
			record_link(key)
			print ++embed "\t" key >> embeds
			# own paragraph, inside same quote/list
			empty_line = prefix
			sub(/[ \t]+$/, "", empty_line)
			print empty_line
			print prefix embed_mark(embed)
			print empty_line
			next
		}
	}
	line = convert_links(convert_wikilinks(line))
	# lowdown reads `[9] ([text](url))` as link despite space
	gsub(/\] \(\[/, "] \\([", line)
	if (ext == "html") line = convert_image_sources(line)
	line = show_code(line)
	if (match(line, /^> *\[![A-Za-z]+\][+-]?/)) {
		head = substr(line, RSTART, RLENGTH)
		title = substr(line, RLENGTH + 1)
		sub(/^ +/, "", title)
		type = head
		sub(/^> *\[!/, "", type)
		sub(/\].*/, "", type)
		type = tolower(type)
		if (is_language(type)) {
			if (ext == "html") print "> " callout_mark("none", type, title) "\n>"
			else {
				in_language = 1
				if (title != "") print title "\n"
			}
			next
		}
		if (title == "") title = toupper(substr(type, 1, 1)) substr(type, 2)
		fold = (head ~ /-$/) ? "shut" : (head ~ /\+$/) ? "open" : "none"
		print "> " (ext == "html" ? callout_mark(fold, type, title) : "**" title "**")
		print ">"
		next
	}
	print line
}
