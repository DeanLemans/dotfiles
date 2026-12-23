# mermaid flowcharts in html > svg by graphviz: -v dir=<tmp dir> -v page=<for errors>
# knows only what vault uses, rest stops build
function fail(why) {
	print "mermaid in " page ": " why > "/dev/stderr"
	failed = 1
	exit 1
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

# dot string, wraps long labels like mermaid
function quoted(s,    parts, words, n, w, i, j, line, out) {
	n = split(s, parts, /<br *\/?>/)
	out = ""
	for (i = 1; i <= n; i++) {
		w = split(parts[i], words, / +/)
		line = ""
		for (j = 1; j <= w; j++) {
			if (line != "" && length(line) + length(words[j]) > 28) {
				out = out dotted(line) "\\n"
				line = ""
			}
			line = line (line == "" ? "" : " ") words[j]
		}
		out = out dotted(line) (i < n ? "\\n" : "")
	}
	return "\"" out "\""
}
function dotted(s) {
	gsub(/\\/, "\\\\", s)
	gsub(/"/, "\\\"", s)
	return s
}

function skip() { sub(/^[ \t]+/, "", rest) }

# reads 1 node off `rest`, returns id
function node(    id, open, close_, end, text) {
	skip()
	if (!match(rest, /^[A-Za-z0-9_]+/)) fail("cant read " rest)
	id = substr(rest, 1, RLENGTH)
	rest = substr(rest, RLENGTH + 1)
	if (!(id in label)) {
		order[++nodes] = id
		label[id] = id
		shape[id] = "box"
	}
	# belongs to first subgraph that names it
	if (current && !(id in inside_of)) inside_of[id] = current
	open = substr(rest, 1, 1)
	if (open != "[" && open != "(" && open != "{") return id
	if (substr(rest, 1, 2) == "((") open = "(("
	label[id] = bracketed(open, open == "[" ? "]" : open == "(" ? ")" : open == "((" ? "))" : "}")
	shape[id] = open == "[" ? "box" : open == "(" ? "rounded" : open == "((" ? "circle" : "diamond"
	return id
}

# reads [x]/["x"] off `rest`, returns x
function bracketed(open, close_,    end, text) {
	rest = substr(rest, length(open) + 1)
	if (substr(rest, 1, 1) == "\"") {
		rest = substr(rest, 2)
		close_ = "\"" close_
	}
	end = index(rest, close_)
	if (!end) fail("unclosed label " rest)
	text = substr(rest, 1, end - 1)
	if (close_ !~ /^"/ && text ~ /^[[({\/\\>]/) fail("unknown node shape " rest)
	rest = substr(rest, end + length(close_))
	return text
}

# `subgraph id`, `subgraph id[title]`, `subgraph some title`
function subgraph(line,    id, title) {
	rest = line
	sub(/^subgraph[ \t]+/, "", rest)
	id = title = rest
	if (match(rest, /^[A-Za-z0-9_]+[ \t]*\[/)) {
		id = substr(rest, 1, RLENGTH - 1)
		sub(/[ \t]+$/, "", id)
		rest = substr(rest, RLENGTH)
		title = bracketed("[", "]")
		if (rest != "") fail("cant read " rest)
	}
	subgraph_id[++subgraphs] = id
	subgraph_title[subgraphs] = title
	above[subgraphs] = current
	current = subgraphs
}

# k = subgraph, 0 = whole diagram. also fills `spoken`
function contents(k, dot,    i, id, attributes, names) {
	for (i = 1; i <= nodes; i++) {
		id = order[i]
		if (inside_of[id] + 0 != k) continue
		attributes = "label=" quoted(label[id])
		if (shape[id] == "rounded") attributes = attributes ", style=rounded"
		if (shape[id] == "diamond" || shape[id] == "circle") attributes = attributes ", shape=" shape[id]
		print "\"" id "\" [" attributes "]" > dot
		names = names (names == "" ? "" : ", ") plain(label[id])
	}
	for (i = 1; i <= subgraphs; i++) {
		if (above[i] != k) continue
		print "subgraph cluster_" i " {\nlabel=" quoted(subgraph_title[i]) > dot
		names = names (names == "" ? "" : ", ") plain(subgraph_title[i])
		contents(i, dot)
		print "}" > dot
	}
	if (k) spoken = spoken " " plain(subgraph_title[k]) " contains " names ";"
}

# a & b > "a b"
function group(    ids) {
	ids = node()
	skip()
	while (substr(rest, 1, 1) == "&") {
		rest = substr(rest, 2)
		ids = ids " " node()
		skip()
	}
	return ids
}

function statement(line,    from, to, arrow, text, f, t, a, b, i, j) {
	rest = line
	from = group()
	while (rest != "") {
		if (!match(rest, /^(-->|---|-\.->)/)) fail("unknown arrow " rest)
		arrow = substr(rest, 1, RLENGTH)
		rest = substr(rest, RLENGTH + 1)
		skip()
		text = ""
		if (substr(rest, 1, 1) == "|") {
			if (substr(rest, 2, 1) == "\"") {
				# quoted label may hold |
				i = index(substr(rest, 3), "\"|")
				if (!i) fail("unclosed arrow label " rest)
				text = substr(rest, 3, i - 1)
				rest = substr(rest, i + 4)
			} else {
				i = index(substr(rest, 2), "|")
				if (!i) fail("unclosed arrow label " rest)
				text = substr(rest, 2, i - 1)
				rest = substr(rest, i + 2)
			}
		}
		to = group()
		f = split(from, a, " ")
		t = split(to, b, " ")
		for (i = 1; i <= f; i++)
			for (j = 1; j <= t; j++) {
				edges++
				tail[edges] = a[i]
				head[edges] = b[j]
				line_[edges] = arrow
				note[edges] = text
			}
		from = to
	}
}

function plain(s) {
	gsub(/<br *\/?>/, " ", s)
	return s
}

function draw(    dot, svg, i, attributes, part, started) {
	if (direction == "") fail("empty diagram")
	if (current) fail("subgraph w/o end")
	for (i = 1; i <= subgraphs; i++) if (subgraph_id[i] in label) fail("arrow to the subgraph " subgraph_id[i])
	dot = dir "/mermaid.dot"
	svg = dir "/mermaid.svg"
	print "digraph {" > dot
	print "rankdir=" direction "; bgcolor=transparent; fontname=\"sans-serif\"; fontsize=12" > dot
	print "node [shape=box, fontname=\"sans-serif\", fontsize=12, margin=\"0.15,0.08\"]" > dot
	print "edge [fontname=\"sans-serif\", fontsize=10]" > dot
	spoken = "flowchart:"
	contents(0, dot)
	for (i = 1; i <= edges; i++) {
		attributes = note[i] == "" ? "" : "label=" quoted(note[i])
		if (line_[i] == "-.->") attributes = attributes (attributes == "" ? "" : ", ") "style=dashed"
		if (line_[i] == "---") attributes = attributes (attributes == "" ? "" : ", ") "arrowhead=none"
		print "\"" tail[i] "\" -> \"" head[i] "\" [" attributes "]" > dot
		spoken = spoken " " plain(label[tail[i]]) " to " plain(label[head[i]]) (note[i] == "" ? "" : " (" plain(note[i]) ")") ";"
	}
	print "}" > dot
	close(dot)
	if (system("dot -Tsvg '" dot "' > '" svg "'") != 0) fail("graphviz failed")

	printf "<figure class=\"mermaid\">"
	started = 0
	while ((getline part < svg) > 0) {
		# no ids ∵ 2 diagrams on page would share them
		if (part ~ /^<svg/) {
			started = 1
			sub(/^<svg/, "<svg role=\"img\" aria-label=\"" attribute(spoken) "\"", part)
		}
		if (!started) continue
		gsub(/ id="[^"]*"/, "", part)
		print part
	}
	close(svg)
	print "</figure>"
}

# for attribute + replacement of sub()
function attribute(s) {
	s = esc(s)
	gsub(/&/, "\\\\&", s)
	return s
}

{
	if (!inside) {
		at = index($0, "<pre><code class=\"language-mermaid\">")
		if (!at) {
			print
			next
		}
		printf "%s", substr($0, 1, at - 1)
		$0 = substr($0, at + length("<pre><code class=\"language-mermaid\">"))
		inside = 1
		direction = ""
		nodes = edges = subgraphs = current = 0
		split("", label)
		split("", inside_of)
	}
	after = ""
	at = index($0, "</code></pre>")
	if (at) {
		after = substr($0, at + length("</code></pre>"))
		$0 = substr($0, 1, at - 1)
	}
	line = unescape($0)
	gsub(/^[ \t]+|[ \t;]+$/, "", line)
	if (line != "" && line !~ /^%%/) {
		if (direction == "") {
			if (line !~ /^(flowchart|graph) +(LR|RL|TD|TB|BT)$/) fail("only flowcharts, not: " line)
			sub(/^[a-z]+ +/, "", line)
			direction = line == "TD" ? "TB" : line
		} else if (line ~ /^subgraph[ \t]/) subgraph(line)
		else if (line == "end") {
			if (!current) fail("end w/o subgraph")
			current = above[current]
		} else statement(line)
	}
	if (at) {
		draw()
		inside = 0
		if (after != "") print after
	}
}

END { if (!failed && inside) fail("unclosed code block") }
