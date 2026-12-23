# mermaid pie charts + sequence diagrams in html > svg, other blocks go on to mermaid.awk: -v page=<for errors>
function fail(why) { stop_build("mermaid in " page ": " why) }
function trimmed(s) { gsub(/^[ \t]+|[ \t;]+$/, "", s); return s }
function svg_text(x, y, s, anchor) {
	gsub(/<br *\/?>/, " ", s)
	return "<text x=\"" x "\" y=\"" y "\"" (anchor == "" ? "" : " text-anchor=\"" anchor "\"") ">" esc(s) "</text>\n"
}
function svg_line(x1, y1, x2, y2, more) {
	return "<line x1=\"" x1 "\" y1=\"" y1 "\" x2=\"" x2 "\" y2=\"" y2 "\" stroke=\"black\"" more "/>\n"
}
function svg_box(x, y, width, height, more) {
	return "<rect x=\"" x "\" y=\"" y "\" width=\"" width "\" height=\"" height "\" rx=\"4\" stroke=\"black\"" more "/>\n"
}
# 14px letters ≈ 7.5 wide
function text_width(s) { return length(s) * 7.5 + 20 }
function show(width, height, spoken, svg) {
	printf "%s", before
	print "<figure class=\"mermaid\"><svg role=\"img\" aria-label=\"" esc(spoken) "\" width=\"" width "\" height=\"" height "\" viewBox=\"0 0 " width " " height "\" font-family=\"sans-serif\" font-size=\"14\">"
	printf "%s", svg
	print "</svg></figure>"
}

function pie(    i, s, title, at, name, value, n, total, angle, next_angle, svg, spoken, width) {
	s = trimmed(line[first])
	sub(/^pie[ \t]*/, "", s)
	sub(/^showData[ \t]*/, "", s)
	for (i = first; i <= lines; i++) {
		if (i > first) s = trimmed(line[i])
		if (s == "" || s ~ /^%%/) continue
		if (sub(/^title[ \t]+/, "", s)) title = s
		else if (s ~ /^"[^"]*"[ \t]*:[ \t]*[0-9.]+$/) {
			at = index(substr(s, 2), "\"")
			name[++n] = substr(s, 2, at - 1)
			value[n] = substr(s, at + 2)
			sub(/^[ \t]*:[ \t]*/, "", value[n])
			total += value[n]
		} else fail("cant read in pie: " s)
	}
	if (!total) fail("pie w/o values")
	spoken = "pie chart" (title == "" ? "" : " " title) ":"
	angle = -atan2(0, -1) / 2
	svg = title == "" ? "" : svg_text(10, 20, title)
	width = text_width(title)
	for (i = 1; i <= n; i++) {
		next_angle = angle + 2 * atan2(0, -1) * value[i] / total
		# arc cant go whole way round
		if (value[i] == total) svg = svg "<circle cx=\"110\" cy=\"140\" r=\"100\" class=\"slice1\"/>\n"
		else if (value[i] > 0) svg = svg sprintf("<path class=\"slice%d\" d=\"M110 140L%.1f %.1fA100 100 0 %d 1 %.1f %.1fz\"/>\n", (i - 1) % 8 + 1,
			110 + 100 * cos(angle), 140 + 100 * sin(angle), value[i] / total > .5, 110 + 100 * cos(next_angle), 140 + 100 * sin(next_angle))
		angle = next_angle
		s = sprintf("%s: %s (%d%%)", name[i], value[i], 100 * value[i] / total + .5)
		svg = svg "<rect class=\"slice" (i - 1) % 8 + 1 "\" x=\"240\" y=\"" 28 + i * 24 "\" width=\"14\" height=\"14\"/>\n" svg_text(262, 40 + i * 24, s)
		if (width < 262 + text_width(s)) width = 262 + text_width(s)
		spoken = spoken " " s ";"
	}
	show(width, n * 24 + 50 > 250 ? n * 24 + 50 : 250, spoken, svg)
}

function person(id) {
	id = trimmed(id)
	if (id == "") fail("nobody in sequence: " reading)
	if (!(id in place)) {
		people[place[id] = ++persons] = id
		called[id] = id
	}
	return place[id]
}
# room between 2 neighbours ∴ text of message fits
function make_room(from, to, needed,    i, swap) {
	if (from > to) { swap = from; from = to; to = swap }
	for (i = from; i < to; i++) if (gap[i] < needed / (to - from)) gap[i] = needed / (to - from)
}
function arrow_head(x, y, side, kind) {
	if (kind ~ /x$/) return svg_line(x - 5, y - 5, x + 5, y + 5) svg_line(x - 5, y + 5, x + 5, y - 5)
	if (kind ~ /\)$/) return "<path fill=\"none\" stroke=\"black\" d=\"M" x - 9 * side " " y - 5 "L" x " " y "L" x - 9 * side " " y + 5 "\"/>\n"
	if (kind !~ />>$/) return ""
	return "<path fill=\"black\" d=\"M" x " " y "L" x - 9 * side " " y - 5 "V" y + 5 "z\"/>\n"
}
# 2 rounds: 1. who + how wide, 2. draw
function sequence(    round, i, s, id, y, body, kind, at, from, to, text, a, b, side, spoken, depth, top, label, x, width, bottom, dash) {
	split("", place); split("", people); split("", called); split("", gap)
	persons = 0
	for (round = 1; round <= 2; round++) {
		y = 60
		depth = number = numbered = 0
		if (round == 2) {
			x[1] = 20 + text_width(called[people[1]]) / 2
			if (left_room > x[1]) x[1] = left_room
			for (i = 2; i <= persons; i++) x[i] = x[i - 1] + (gap[i - 1] > 40 ? gap[i - 1] : 40)
			width = x[persons] + (right_room > 60 ? right_room : 60) + text_width(called[people[persons]]) / 2
			spoken = "sequence diagram:"
		} else left_room = right_room = 0
		for (i = first + 1; i <= lines; i++) {
			reading = s = trimmed(line[i])
			if (s == "" || s ~ /^%%/ || s ~ /^(activate|deactivate)[ \t]/) continue
			if (s == "autonumber") { numbered = 1; continue }
			if (s ~ /^(participant|actor)[ \t]/) {
				sub(/^[a-z]+[ \t]+/, "", s)
				at = index(s, " as ")
				id = at ? substr(s, 1, at - 1) : s
				person(id)
				if (at) called[trimmed(id)] = trimmed(substr(s, at + 4))
				continue
			}
			if (s ~ /^(loop|alt|opt|par|critical|break)([ \t]|$)/) {
				top[++depth] = y - 14
				label[depth] = s
				y += 34
				continue
			}
			if (s ~ /^(else|and|option)([ \t]|$)/) {
				if (!depth) fail(s " outside of block")
				if (round == 2) body = body svg_line(depth * 6, y - 14, width - depth * 6, y - 14, " stroke-dasharray=\"4\"") svg_text(depth * 6 + 8, y + 4, s)
				y += 34
				continue
			}
			if (s == "end") {
				if (!depth) fail("end w/o block")
				if (round == 2) body = body svg_box(depth * 6, top[depth], width - depth * 12, y - top[depth] - 10, " fill=\"none\"") svg_text(depth * 6 + 8, top[depth] + 18, label[depth])
				depth--
				y += 12
				continue
			}
			if (s ~ /^[Nn]ote (over|left of|right of) [^:]+:/) {
				kind = s
				sub(/^[Nn]ote /, "", kind)
				at = index(s, ":")
				text = trimmed(substr(s, at + 1))
				id = substr(s, 1, at - 1)
				sub(/^[Nn]ote (over|left of|right of) /, "", id)
				at = index(id, ",")
				from = person(at ? substr(id, 1, at - 1) : id)
				to = at ? person(substr(id, at + 1)) : from
				if (from > to) { a = from; from = to; to = a }
				a = text_width(text)
				if (round == 1) {
					if (from < to) make_room(from, to, a - 20)
					else if (kind ~ /^over/) {
						make_room(from, from + 1, a / 2 + 20)
						if (from > 1) make_room(from - 1, from, a / 2 + 20)
						if (from == 1 && left_room < a / 2 + 20) left_room = a / 2 + 20
					} else if (kind ~ /^right/) make_room(from, from + 1, a + 20)
					else if (from > 1) make_room(from - 1, from, a + 20)
					else if (left_room < a + 20) left_room = a + 20
					if (right_room < a + 20) right_room = a + 20
				} else {
					if (from < to) { b = x[from] - 10; a = x[to] - x[from] + 20 }
					else b = kind ~ /^over/ ? x[from] - a / 2 : kind ~ /^right/ ? x[from] + 10 : x[from] - a - 10
					body = body svg_box(b, y - 14, a, 28, " class=\"note\"") svg_text(b + a / 2, y + 5, text, "middle")
					spoken = spoken " note: " text ";"
				}
				y += 44
				continue
			}
			if (!match(s, /(<<)?--?(>>|>|x|\))[+-]?/)) fail("cant read in sequence: " s)
			kind = substr(s, RSTART, RLENGTH)
			from = person(substr(s, 1, RSTART - 1))
			s = substr(s, RSTART + RLENGTH)
			sub(/[+-]$/, "", kind)
			at = index(s, ":")
			if (!at) fail("message w/o : text: " reading)
			to = person(substr(s, 1, at - 1))
			text = trimmed(substr(s, at + 1))
			if (numbered) text = ++number ". " text
			if (round == 1) {
				if (from != to) make_room(from, to, text_width(text))
				else {
					make_room(from, from + 1, text_width(text) + 40)
					if (right_room < text_width(text) + 40) right_room = text_width(text) + 40
				}
			} else {
				a = x[from]
				b = x[to]
				side = a > b ? -1 : 1
				dash = kind ~ /--/ ? " stroke-dasharray=\"5\"" : ""
				if (from == to) {
					body = body "<path fill=\"none\" stroke=\"black\"" dash " d=\"M" a " " y - 6 "h30v16h-30\"/>\n" arrow_head(a, y + 10, -1, kind) svg_text(a + 38, y + 6, text)
				} else body = body svg_line(a, y, b, y, dash) arrow_head(b, y, side, kind) (kind ~ /^<</ ? arrow_head(a, y, -side, ">>") : "") svg_text((a + b) / 2, y - 7, text, "middle")
				spoken = spoken " " called[people[from]] " to " called[people[to]] ": " text ";"
			}
			y += 40
		}
		if (depth) fail("block w/o end")
		if (!persons) fail("empty sequence")
		if (round == 1)
			for (i = 1; i < persons; i++) make_room(i, i + 1, (text_width(called[people[i]]) + text_width(called[people[i + 1]])) / 2 + 20)
	}
	bottom = y
	s = ""
	for (i = 1; i <= persons; i++) {
		a = text_width(called[people[i]])
		s = s svg_line(x[i], 32, x[i], bottom, " stroke-opacity=\".4\"") svg_box(x[i] - a / 2, 4, a, 28, " class=\"note\"") svg_text(x[i], 23, called[people[i]], "middle")
	}
	show(width, bottom + 10, spoken, s body)
}

!inside {
	at = index($0, "<pre><code class=\"language-mermaid\">")
	if (!at) { print; next }
	before = substr($0, 1, at - 1)
	$0 = substr($0, at + 36)
	inside = 1
	lines = 0
}
{
	at = index($0, "</code></pre>")
	raw[++lines] = at ? substr($0, 1, at - 1) : $0
	line[lines] = unescape(raw[lines])
	if (!at) next
	after = substr($0, at + 13)
	inside = 0
	for (first = 1; first < lines && trimmed(line[first]) ~ /^(%%.*)?$/; first++) {}
	if (trimmed(line[first]) ~ /^pie([ \t]|$)/) pie()
	else if (trimmed(line[first]) == "sequenceDiagram") sequence()
	else {
		printf "%s<pre><code class=\"language-mermaid\">", before
		for (i = 1; i < lines; i++) print raw[i]
		print raw[lines] "</code></pre>" after
		next
	}
	if (after != "") print after
}
END { if (!failed && inside) fail("unclosed code block") }
