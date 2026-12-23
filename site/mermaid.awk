# mermaid flowcharts, state diagrams + mindmaps in html > svg by graphviz: -v dir=<tmp dir> -v page=<for errors>
# pies + sequences: diagrams.awk before this. what it doesnt know stops build
function fail(why) { stop_build("mermaid in " page ": " why) }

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

function add_node(id, text, looks) {
	if (!(id in label)) {
		order[++nodes] = id
		label[id] = text
		shape[id] = looks
	}
	# belongs to first subgraph that names it
	if (current && !(id in inside_of)) inside_of[id] = current
	return id
}

# reads 1 node off `rest`, returns id
function node(    id, open) {
	skip()
	if (!match(rest, /^[A-Za-z0-9_]+/)) fail("cant read " rest)
	id = substr(rest, 1, RLENGTH)
	rest = substr(rest, RLENGTH + 1)
	add_node(id, id, kind == "state" ? "rounded" : "box")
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
		# dots where state diagram starts + ends
		if (shape[id] == "dot" || shape[id] == "ring")
			attributes = "label=\"\", shape=circle, style=filled, fillcolor=black, width=.2, fixedsize=true" (shape[id] == "ring" ? ", peripheries=2" : "")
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

# [*] = start or end, every state w/ states in it has own ones
function state(name, is_end) {
	name = trimmed(name)
	if (name == "[*]") return add_node((is_end ? "end_" : "start_") current, is_end ? "end" : "start", is_end ? "ring" : "dot")
	if (name !~ /^[^ \t:"]+$/) fail("cant read state " name)
	return add_node(name, name, "rounded")
}
function trimmed(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
function state_line(line,    at, text, id) {
	if (line ~ /^direction +(LR|RL|TB|BT)$/) {
		sub(/^direction +/, "", line)
		# graphviz has 1 direction for all
		if (!current) direction = line
	} else if (line == "}") {
		if (!current) fail("} w/o state")
		current = above[current]
	} else if (line ~ /^state +.*\{$/) {
		sub(/^state +/, "", line)
		sub(/[ \t]*\{$/, "", line)
		text = line
		if (match(line, /^".*" +as +/)) {
			text = substr(line, 2, index(substr(line, 2), "\"") - 1)
			line = substr(line, RLENGTH + 1)
		}
		subgraph_id[++subgraphs] = line
		subgraph_title[subgraphs] = text
		above[subgraphs] = current
		current = subgraphs
	} else if (match(line, /^state +".*" +as +/)) {
		id = state(substr(line, RLENGTH + 1))
		text = substr(line, index(line, "\"") + 1)
		label[id] = substr(text, 1, index(text, "\"") - 1)
	} else if (line ~ /^state +[^ ]+ +<<choice>>$/) {
		sub(/^state +/, "", line)
		sub(/ +<<.*/, "", line)
		shape[state(line)] = "diamond"
	} else if ((at = index(line, "-->"))) {
		text = substr(line, at + 3)
		tail[++edges] = state(substr(line, 1, at - 1))
		at = index(text, ":")
		note[edges] = at ? trimmed(substr(text, at + 1)) : ""
		head[edges] = state(at ? substr(text, 1, at - 1) : text, 1)
		line_[edges] = "-->"
	} else if ((at = index(line, ":"))) {
		id = state(substr(line, 1, at - 1))
		label[id] = trimmed(substr(line, at + 1))
	} else {
		sub(/^state +/, "", line)
		state(line)
	}
}

# deeper indent = under line above it
function mindmap_line(line, indent,    id, open) {
	if (line ~ /^:::?/) return
	while (depth && indents[depth] >= indent) depth--
	if (!depth && nodes) fail("mindmap w/ 2 roots: " line)
	id = add_node("m" (nodes + 1), line, "rounded")
	if (match(line, /^[A-Za-z0-9_]*(\(\(|\[|\()/) && line ~ /[])]$/) {
		rest = line
		sub(/^[A-Za-z0-9_]*/, "", rest)
		open = substr(rest, 1, 2) == "((" ? "((" : substr(rest, 1, 1)
		label[id] = bracketed(open, open == "[" ? "]" : open == "(" ? ")" : "))")
		shape[id] = open == "[" ? "box" : open == "(" ? "rounded" : "circle"
	}
	if (depth) {
		tail[++edges] = mind[depth]
		head[edges] = id
		line_[edges] = "---"
		note[edges] = ""
	}
	mind[++depth] = id
	indents[depth] = indent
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
	spoken = kind ":"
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
		nodes = edges = subgraphs = current = depth = 0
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
	indent = match(line, /[^ \t]/) - 1
	gsub(/^[ \t]+|[ \t;]+$/, "", line)
	if (line != "" && line !~ /^%%/) {
		if (direction == "") {
			if (line ~ /^stateDiagram(-v2)?$/) {
				kind = "state"
				direction = "TB"
			} else if (line == "mindmap") {
				kind = "mindmap"
				direction = "LR"
			} else {
				if (line !~ /^(flowchart|graph) +(LR|RL|TD|TB|BT)$/) fail("only flowcharts, states, mindmaps, pies + sequences, not: " line)
				kind = "flowchart"
				sub(/^[a-z]+ +/, "", line)
				direction = line == "TD" ? "TB" : line
			}
		} else if (kind == "state") state_line(line)
		else if (kind == "mindmap") mindmap_line(line, indent)
		else if (line ~ /^subgraph[ \t]/) subgraph(line)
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
