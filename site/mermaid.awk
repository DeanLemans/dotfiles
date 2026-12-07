# mermaid flowcharts in html (stdin) > svg drawn by graphviz
#   awk -v dir=<tmp dir> -v page=<page, for errors> -f lib.awk -f mermaid.awk body.html
# only: flowchart|graph LR RL TD TB BT, nodes id id[x] id(x) id{x} (quotes + <br/> in x),
# --> --- -.-> w/ an optional |label|, chains, a & b, %% comments. anything else stops the build
function fail(why) {
	print "mermaid in " page ": " why > "/dev/stderr"
	failed = 1
	exit 1
}

# lowdown escapes the code block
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

# a dot string. long labels wrap like mermaid does, <br/> is a line break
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

# reads one node off `rest`, returns its id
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
	open = substr(rest, 1, 1)
	if (open != "[" && open != "(" && open != "{") return id
	close_ = open == "[" ? "]" : open == "(" ? ")" : "}"
	if (substr(rest, 2, 1) == "\"") {
		end = index(substr(rest, 3), "\"" close_)
		if (!end) fail("unclosed label " rest)
		text = substr(rest, 3, end - 1)
		rest = substr(rest, end + 4)
	} else {
		end = index(rest, close_)
		if (!end) fail("unclosed label " rest)
		text = substr(rest, 2, end - 2)
		if (text ~ /^[[({\/\\>]/) fail("unknown node shape " rest)
		rest = substr(rest, end + 1)
	}
	label[id] = text
	shape[id] = open == "[" ? "box" : open == "(" ? "rounded" : "diamond"
	return id
}

# a & b & c > "a b c"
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
				# quoted: it may hold a |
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

function draw(    dot, svg, i, id, attributes, spoken, part, started) {
	if (direction == "") fail("empty diagram")
	dot = dir "/mermaid.dot"
	svg = dir "/mermaid.svg"
	print "digraph {" > dot
	print "rankdir=" direction "; bgcolor=transparent" > dot
	print "node [shape=box, fontname=\"sans-serif\", fontsize=12, margin=\"0.15,0.08\"]" > dot
	print "edge [fontname=\"sans-serif\", fontsize=10]" > dot
	for (i = 1; i <= nodes; i++) {
		id = order[i]
		attributes = "label=" quoted(label[id])
		if (shape[id] == "rounded") attributes = attributes ", style=rounded"
		if (shape[id] == "diamond") attributes = attributes ", shape=diamond"
		print "\"" id "\" [" attributes "]" > dot
	}
	spoken = "flowchart:"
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
		# no xml prolog, no ids: 2 diagrams on a page would share them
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

# escaped for an attribute, and for the replacement of sub()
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
		nodes = edges = 0
		split("", label)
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
		} else statement(line)
	}
	if (at) {
		draw()
		inside = 0
		if (after != "") print after
	}
}

END { if (!failed && inside) fail("unclosed code block") }
