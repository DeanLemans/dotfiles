# obsidian base > html/gemtext links: -v ext=html|gmi -v this=</page that shows it> [-v vault=<addresses of all files> -v assets=<images>] file.base pages.tsv links properties
# views: table, list, cards, gallery (only image + name), board (= kanban)
# filters + formulas = same language: https://help.obsidian.md/bases/syntax
# what it doesnt know stops build ∴ table never shows wrong rows

# value = letter of its type + text: s text  n number  b true/false  z nothing  f page of file
# k address \002 shown text (link)  l value \001 value \001 (list)  o page of note  m page of formulas
function fail(why) {
	stop_build(base ": " why (reading == "" ? "" : " in " reading))
}
function kind(v) { return substr(v, 1, 1) }
function bool(yes) { return yes ? "btrue" : "bfalse" }
function typed(s) {
	if (s == "") return "z"
	if (s == "true" || s == "false") return "b" s
	return (s ~ /^-?[0-9]+(\.[0-9]+)?$/ ? "n" : "s") s
}
function truthy(v) { return kind(v) == "n" ? substr(v, 2) + 0 != 0 : v !~ /^(bfalse|z|s|l)$/ }
function text(v,    n, i, part, all) {
	if (v ~ /^[om]/) fail("cant show whole note")
	if (v ~ /^f/) return name_of(substr(v, 2))
	if (v ~ /^k/) return substr(v, index(v, "\002") + 1)
	if (v !~ /^l/) return substr(v, 2)
	n = split(substr(v, 2), part, "\001")
	for (i = 1; i < n; i++) all = all (i > 1 ? ", " : "") text(part[i])
	return all
}
function html(v,    n, i, part, all, address) {
	if (v ~ /^k/) {
		address = substr(v, 2, index(v, "\002") - 2)
		return "<a href=\"" esc(address ~ /^\// ? address ".html" : address) "\">" esc(text(v)) "</a>"
	}
	if (v !~ /^l/) return esc(text(v))
	n = split(substr(v, 2), part, "\001")
	for (i = 1; i < n; i++) all = all (i > 1 ? ", " : "") html(part[i])
	return all
}
function number(v) {
	if (v ~ /^b/) return v == "btrue"
	if (v !~ /^n/) fail("not a number: " text(v))
	return substr(v, 2) + 0
}
function list_of(s,    n, i, part, all) {
	n = split(s, part, ",")
	for (i = 1; i <= n; i++) if (part[i] != "") all = all "s" part[i] "\001"
	return "l" all
}

### notes
function name_of(page) { return last_part(field[page, "path"]) }
function last_part(path) { sub(/^.*\//, "", path); return path }
function property(page, name) {
	if (name == "tags") return list_of(field[page, "tags"])
	if (name in note_column) return typed(field[page, name])
	# typo = no note has it
	if (!(name in known)) fail("no note has property " name)
	return is_list[page, name] ? list_of(other[page, name]) : typed(other[page, name])
}
function formula(page, name,    v) {
	if (!(name in formulas)) fail("no formula " name)
	if (busy[name]) fail("formula " name " uses itself")
	busy[name] = 1
	v = evaluate(formulas[name], page)
	busy[name] = 0
	return v
}
function link(page, shown) { return "k/" page "\002" (shown == "" ? name_of(page) : shown) }
function cell(page, name) {
	# like quartz: file name + title link to note
	if (name == "file.name") return link(page)
	if (name == "title") return link(page, text(property(page, name)))
	if (sub(/^formula\./, "", name)) return formula(page, name)
	if (sub(/^file\./, "", name)) return member("f" page, name)
	sub(/^note\./, "", name)
	return property(page, name)
}
# "[[Folder/Note|text]]" > page
function find_note(name) {
	gsub(/^\[\[|\]\]$/, "", name)
	sub(/[|#].*/, "", name)
	sub(/\.md$/, "", name)
	return page_named[tolower(name)]
}
function target(v,    page) {
	if (v ~ /^f/) return substr(v, 2)
	if (v ~ /^k\//) return substr(v, 3, index(v, "\002") - 3)
	page = find_note(text(v))
	if (page == "") fail("no published note " text(v))
	return page
}
function tagged(page, tag,    n, i, one) {
	sub(/^#/, "", tag)
	n = split(field[page, "tags"], one, ",")
	for (i = 1; i < n; i++) if (index(one[i] "/", tag "/") == 1) return 1
	return 0
}

### what expressions can do
function member(v, name,    page, path, part) {
	page = substr(v, 2)
	if (v ~ /^m/) return formula(page, name)
	if (v ~ /^o/) return name == "file" ? "f" page : property(page, name)
	if (v ~ /^f/) {
		path = field[page, "path"]
		if (name == "name") return "s" name_of(page) ".md"
		if (name == "basename") return "s" name_of(page)
		if (name == "path") return "s" path ".md"
		if (name == "folder") return "s" (sub(/\/[^\/]*$/, "", path) ? path : "")
		if (name == "ext") return "smd"
		if (name == "tags") return property(page, "tags")
		if (name == "properties") return "o" page
	}
	if (name == "length" && v ~ /^l/) return "n" (split(page, part, "\001") + (page == "" ? 0 : -1))
	if (name == "length" && v ~ /^[sz]/) return "n" length(page)
	fail("unknown property ." name)
}
function has(v, wanted,    n, i, part) {
	if (v !~ /^l/) return index(text(v), wanted) > 0
	n = split(substr(v, 2), part, "\001")
	for (i = 1; i < n; i++) if (text(part[i]) == wanted) return 1
	return 0
}
function round(x, digits) { x = x * 10 ^ digits + .5; return (int(x) - (x < int(x))) / 10 ^ digits }
function slice(s, from, to) {
	if (from < 0) from = length(s) + from
	if (to < 0) to = length(s) + to
	return substr(s, from + 1, to - from)
}
function call_function(name, v, arg, n,    s, a, i, part, all, page) {
	if (!(name in needs)) fail("unknown function " name "()")
	if (n < needs[name]) fail(name "() needs " needs[name] " values")
	if (v == "") {
		if (name == "if") return truthy(arg[1]) ? arg[2] : (n > 2 ? arg[3] : "z")
		if (name == "list") return arg[1] ~ /^l/ ? arg[1] : "l" arg[1] "\001"
		if (name == "number") return arg[1] ~ /^z/ ? "z" : "n" number(typed(text(arg[1])))
		if (name == "link") {
			s = text(arg[1])
			a = n > 1 ? text(arg[2]) : ""
			if (s ~ /^https?:/) return "k" s "\002" (a == "" ? s : a)
			page = find_note(s)
			return page == "" ? "s" (a == "" ? s : a) : link(page, a)
		}
		if (name == "min" || name == "max") {
			a = number(arg[1])
			for (i = 2; i <= n; i++) if (name == "min" ? number(arg[i]) < a : number(arg[i]) > a) a = number(arg[i])
			return "n" a
		}
		fail(name "() needs something before it, like title." name "()")
	}
	if (name == "isTruthy") return bool(truthy(v))
	if (name == "isType") return bool(type_name[kind(v)] == text(arg[1]))
	if (name == "toString") return "s" text(v)
	if (v ~ /^f/) {
		page = substr(v, 2)
		if (name == "asLink") return link(page, n ? text(arg[1]) : "")
		if (name == "hasLink") return bool(("/" page, "/" target(arg[1])) in linked)
		if (name == "hasProperty") return bool((page, text(arg[1])) in other)
		if (name == "inFolder") {
			s = text(arg[1])
			sub(/\/$/, "", s)
			return bool(index(field[page, "path"], s "/") == 1)
		}
		if (name == "hasTag") {
			for (i = 1; i <= n; i++) if (tagged(page, text(arg[i]))) return "btrue"
			return "bfalse"
		}
	} else if (v ~ /^[lsnbz]/) {
		if (name == "isEmpty") return bool(v ~ /^[lsz]$/)
		if (name ~ /^contains/) {
			for (i = 1; i <= n; i++) if (has(v, text(arg[i])) == (name == "containsAny")) break
			return bool((name == "containsAny") == (i <= n))
		}
	}
	if (v ~ /^l/ && name == "join") {
		n = split(substr(v, 2), part, "\001")
		for (i = 1; i < n; i++) all = all (i > 1 ? text(arg[1]) : "") text(part[i])
		return "s" all
	}
	if (v ~ /^[nz]/ && name ~ /^(abs|ceil|floor|round|toFixed)$/) {
		if (v == "z") return v
		s = number(v)
		a = n ? number(arg[1]) : 0
		if (name == "abs") return "n" (s < 0 ? -s : s)
		if (name == "ceil") return "n" (int(s) + (s > int(s)))
		if (name == "floor") return "n" (int(s) - (s < int(s)))
		if (name == "round") return "n" round(s, a)
		return "s" sprintf("%." a "f", s)
	}
	if (v ~ /^[snz]/) {
		s = substr(v, 2)
		a = n ? text(arg[1]) : ""
		if (name == "startsWith") return bool(index(s, a) == 1)
		if (name == "endsWith") return bool(length(s) >= length(a) && substr(s, length(s) - length(a) + 1) == a)
		if (name == "lower") return "s" tolower(s)
		if (name == "trim") { gsub(/^[ \t]+|[ \t]+$/, "", s); return "s" s }
		if (name == "slice") return "s" slice(s, number(arg[1]), n > 1 ? number(arg[2]) : length(s))
		if (name == "title") {
			n = split(s, part, " ")
			for (i = 1; i <= n; i++) all = all (i > 1 ? " " : "") toupper(substr(part[i], 1, 1)) substr(part[i], 2)
			return "s" all
		}
		if (name == "replace" || name == "split") {
			if (a == "") fail(name "() needs text to look for")
			# no split() + gsub(): those read a as regex
			while (i = index(s, a)) {
				all = all (name == "split" ? "s" : "") substr(s, 1, i - 1) (name == "split" ? "\001" : text(arg[2]))
				s = substr(s, i + length(a))
			}
			return name == "split" ? "l" all "s" s "\001" : "s" all s
		}
	}
	fail(name "() doesnt work on " type_name[kind(v)])
}
function same(a, b) {
	if (a ~ /^[fk]/ && b ~ /^[fk]/) return target(a) == target(b)
	return text(a) "" == text(b) ""
}
# nothing, then numbers, then text
function rank(v) { return v ~ /^n/ ? 1 : (text(v) == "" ? 0 : 2) }
function less(a, b) {
	if (rank(a) != rank(b)) return rank(a) < rank(b)
	return rank(a) == 1 ? number(a) < number(b) : tolower(text(a)) "" < tolower(text(b)) ""
}
function operate(op, a, b) {
	if (op == "&&") return bool(truthy(a) && truthy(b))
	if (op == "||") return bool(truthy(a) || truthy(b))
	if (op == "==") return bool(same(a, b))
	if (op == "!=") return bool(!same(a, b))
	if (op ~ /[<>]/) {
		if (a == "z" || b == "z") return "bfalse"
		if (op == "<") return bool(less(a, b))
		if (op == ">") return bool(less(b, a))
		return bool(op == "<=" ? !less(b, a) : !less(a, b))
	}
	if (text(a) ~ /^[0-9]+-[0-9]+-[0-9]+/ && (op == "-" || text(b) ~ /^[0-9]+ ?[A-Za-z]+$/)) fail("no maths w/ dates")
	if (op == "+" && (a !~ /^n/ || b !~ /^n/)) return "s" text(a) text(b)
	if (a == "z" || b == "z") return "z"
	a = number(a)
	b = number(b)
	if (op == "+") return "n" (a + b)
	if (op == "-") return "n" (a - b)
	if (op == "*") return "n" (a * b)
	if (b == 0) return "z"
	return "n" (op == "/" ? a / b : a % b)
}

### reader
function split_into_tokens(source,    s) {
	s = source
	count[source] = 0
	while (sub(/^[ \t]+/, "", s) || s != "") {
		if (s == "") return
		if (!match(s, /^("([^"\\]|\\.)*"|'([^'\\]|\\.)*'|[0-9]+(\.[0-9]+)?|[A-Za-z_][A-Za-z0-9_]*|&&|\|\||[=!<>]=|[-+*\/%!<>().,]|\[|\])/)) fail("cant read " s)
		token[source, ++count[source]] = substr(s, 1, RLENGTH)
		s = substr(s, RLENGTH + 1)
	}
}
function evaluate(source, page,    v, old_reading, old_at, old_page) {
	old_reading = reading
	old_at = at
	old_page = note
	reading = source
	at = 1
	note = page
	if (!(source in count)) split_into_tokens(source)
	v = read_expression(1)
	if (at <= count[source]) fail("unexpected " token[source, at])
	reading = old_reading
	at = old_at
	note = old_page
	return v
}
function accept(wanted) {
	if (token[reading, at] != wanted) return 0
	at++
	return 1
}
function expect(wanted) { if (!accept(wanted)) fail("missing " wanted) }
function read_expression(lowest,    v, op) {
	v = read_unary()
	while (strength[op = token[reading, at]] >= lowest) {
		at++
		v = operate(op, v, read_expression(strength[op] + 1))
	}
	return v
}
function read_unary() {
	if (accept("!")) return bool(!truthy(read_unary()))
	if (accept("-")) return "n" (-number(read_unary()))
	return read_members(read_value())
}
function read_value(    t, n, i, arg) {
	t = token[reading, at++]
	if (t == "(") {
		n = read_expression(1)
		expect(")")
		return n
	}
	if (t == "[") {
		n = read_arguments(arg, "]")
		t = "l"
		for (i = 1; i <= n; i++) t = t arg[i] "\001"
		return t
	}
	if (t ~ /^["']/) {
		t = substr(t, 2, length(t) - 2)
		gsub(/\\/, "", t)
		return "s" t
	}
	if (t ~ /^[0-9]/) return "n" t
	if (t == "true" || t == "false") return "b" t
	if (t == "null") return "z"
	if (t !~ /^[A-Za-z_]/) fail(t == "" ? "something missing at end" : "unexpected " t)
	if (accept("(")) {
		n = read_arguments(arg, ")")
		return call_function(t, "", arg, n)
	}
	if (t == "file") return "f" note
	if (t == "note") return "o" note
	if (t == "formula") return "m" note
	if (t == "this") return "o" substr(this, 2)
	return property(note, t)
}
function read_members(v,    name, n, arg, part) {
	while (1) {
		if (accept(".")) {
			name = token[reading, at++]
			if (accept("(")) {
				n = read_arguments(arg, ")")
				v = call_function(name, v, arg, n)
			} else v = member(v, name)
		} else if (accept("[")) {
			name = read_expression(1)
			expect("]")
			if (v ~ /^l/) {
				n = split(substr(v, 2), part, "\001")
				v = number(name) + 1 < n ? part[number(name) + 1] : "z"
			} else v = member(v, text(name))
		} else return v
	}
}
# fills arg, returns how many
function read_arguments(arg, end,    n) {
	split("", arg)
	if (accept(end)) return 0
	do arg[++n] = read_expression(1); while (accept(","))
	expect(end)
	return n
}

### views other than table
# image property: "[[pic.png]]", path, url or #color. returns address
function image_address(name,    file, best) {
	gsub(/^!?\[\[|\]\]$/, "", name)
	sub(/\|.*/, "", name)
	if (name ~ /^https?:/) return name
	if (!vault_read) {
		vault_read = 1
		require_file(vault)
		while ((getline file < vault) > 0) if (is_image(file)) images[file] = 1
	}
	name = "/" slug(name)
	gsub(/\/\.?\//, "/", name)
	# shortest path wins, like find_page_by_name
	for (file in images)
		if (substr("/" file, length("/" file) - length(name) + 1) == name && (best == "" || length(file) < length(best) || (length(file) == length(best) && file < best))) best = file
	if (best == "") fail("no image " name)
	if (assets != "") print best >> assets
	return best
}
function heading_of(name) {
	if (name in shown) return shown[name]
	sub(/^(formula|note)\./, "", name)
	return name
}
# first column = its name, rest under it when not empty
function card(page, v,    out, c, value, cover) {
	if (option[v, "image"] != "" && (value = text(cell(page, option[v, "image"]))) != "") {
		cover = "aspect-ratio:1/" (option[v, "imageAspectRatio"] == "" ? 1 : option[v, "imageAspectRatio"]) ";object-fit:" (option[v, "imageFit"] == "contain" ? "contain" : "cover")
		if (value ~ /^#[0-9A-Fa-f]+$/) out = "<div class=\"cover\" style=\"" cover ";background:" value "\"></div>"
		else out = "<a href=\"/" page ".html\"><img class=\"cover\" loading=\"lazy\" src=\"" esc(image_address(value)) "\" alt=\"" esc(field[page, "title"]) "\" style=\"" cover "\"></a>"
	}
	value = cell(page, columns[v, 1])
	out = out "<p>" (value ~ /^k/ ? html(value) : html(link(page, text(value)))) "</p>"
	if (view_type[v] != "gallery")
		for (c = 2; c <= ncolumns[v]; c++) {
			value = html(cell(page, columns[v, c]))
			if (value != "") out = out "<p><small>" esc(heading_of(columns[v, c])) "</small> " value "</p>"
		}
	return "<li>" out "</li>"
}
function show_cards(v, found,    i) {
	print "<ul class=\"cards\"" (option[v, "cardSize"] == "" ? "" : " style=\"--card-size:" option[v, "cardSize"] "px\"") ">"
	for (i = 1; i <= found; i++) print card(order[i], v)
	print "</ul>"
}
function show_list(v, found,    i, c, value, rest, tag) {
	tag = option[v, "markers"] == "number" ? "ol" : "ul"
	print "<" tag (option[v, "markers"] == "none" ? " class=\"no-markers\"" : "") ">"
	for (i = 1; i <= found; i++) {
		rest = ""
		for (c = 2; c <= ncolumns[v]; c++) {
			value = html(cell(order[i], columns[v, c]))
			if (value == "") continue
			rest = rest (option[v, "indentProperties"] == "true" ? "<li>" value "</li>" : (option[v, "separator"] == "" ? ", " : esc(option[v, "separator"]) " ") value)
		}
		if (option[v, "indentProperties"] == "true" && rest != "") rest = "<ul>" rest "</ul>"
		print "<li>" html(cell(order[i], columns[v, 1])) rest "</li>"
	}
	print "</" tag ">"
}
# 1 column /value of group property, notes w/o it last
function show_board(v, found,    i, j, value, groups, name, size, members, tmp) {
	if (option[v, "group"] == "") fail("board needs groupBy")
	for (i = 1; i <= found; i++) {
		value = text(cell(order[i], option[v, "group"]))
		if (!(value in size)) name[++groups] = value
		size[value]++
		members[value] = members[value] card(order[i], v) "\n"
	}
	for (i = 2; i <= groups; i++)
		for (j = i; j > 1 && (name[j - 1] == "" || (name[j] != "" && (option[v, "group_down"] ? less(typed(name[j - 1]), typed(name[j])) : less(typed(name[j]), typed(name[j - 1]))))); j--) {
			tmp = name[j]
			name[j] = name[j - 1]
			name[j - 1] = tmp
		}
	if ((v, "groups") in option) {
		# only the listed ones, in that order
		groups = 0
		for (i = 1; i <= option[v, "groups"]; i++)
			if (group_order[v, i] in size) name[++groups] = group_order[v, i]
	}
	print "<div class=\"board\" tabindex=\"0\" role=\"group\" aria-label=\"" esc(view_name[v]) "\">"
	for (i = 1; i <= groups; i++)
		print "<section>\n<h3>" (name[i] == "" ? "None" : esc(name[i])) " <small>" size[name[i]] "</small></h3>\n<ul class=\"cards\">\n" members[name[i]] "</ul>\n</section>"
	print "</div>"
}

### base file
# and/or/not lists > 1 expression per view, view 0 = whole base
function add_filter(view, indent, line) {
	if (line ~ /^- /) {
		close_groups(view, indent)
		if (!depth) fail("filter w/o and/or/not: " line)
		filter[view] = filter[view] (fresh ? "" : (group[depth] == "and" ? " && " : " || "))
		sub(/^- +/, "", line)
		indent += 2
	} else if (depth) fail("unknown filter " line)
	fresh = 0
	if (line ~ /^(and|or|not):$/) {
		sub(/:$/, "", line)
		group[++depth] = line
		group_indent[depth] = indent
		filter[view] = filter[view] (line == "not" ? "!(" : "(")
		fresh = 1
	} else filter[view] = filter[view] "(" unquote(line) ")"
}
function close_groups(view, indent) {
	for (; depth && group_indent[depth] > indent; depth--) filter[view] = filter[view] ")"
}
function setting(line) { sub(/^[^:]*: */, "", line); return unquote(line) }
BEGIN {
	base = ARGV[1]
	CONVFMT = "%.15g"
	# rest of note[...] comes from properties file
	n = split("title type category created modified description id", part, " ")
	for (i = 1; i <= n; i++) note_column[part[i]] = 1
	n = split("|| 1 && 2 == 3 != 3 < 4 > 4 <= 4 >= 4 + 5 - 5 * 6 / 6 % 6", part, " ")
	for (i = 1; i < n; i += 2) strength[part[i]] = part[i + 1]
	n = split("s string n number b boolean z null f file k link l list o object m object", part, " ")
	for (i = 1; i < n; i += 2) type_name[part[i]] = part[i + 1]
	# how many values each function needs at least
	n = split("if 2 link 1 list 1 number 1 min 1 max 1 isTruthy 0 isType 1 toString 0 asLink 0 hasLink 1 " \
		"hasProperty 1 hasTag 1 inFolder 1 isEmpty 0 contains 1 containsAll 1 containsAny 1 join 1 abs 0 " \
		"ceil 0 floor 0 round 0 toFixed 1 startsWith 1 endsWith 1 lower 0 trim 0 title 0 slice 1 replace 2 split 1", part, " ")
	for (i = 1; i < n; i += 2) needs[part[i]] = part[i + 1]
}
FILENAME == ARGV[1] {
	line = $0
	sub(/[ \t\r]+$/, "", line)
	if (line == "") next
	indent = match(line, /[^ ]/) - 1
	sub(/^ +/, "", line)
	if (indent == 0 && line !~ /^- /) {
		close_groups(top == "filters" ? 0 : views, -1)
		top = line
		sub(/:.*/, "", top)
		if (top !~ /^(filters|formulas|properties|views)$/) fail("unknown key " line)
		if (top == "filters" && setting(line) != "") add_filter(0, 0, setting(line))
		next
	}
	if (top == "filters") add_filter(0, indent, line)
	else if (top == "formulas") {
		if (indent != 2) fail("unknown formula line " line)
		name = line
		sub(/:.*/, "", name)
		formulas[unquote(name)] = setting(line)
	} else if (top == "properties") {
		if (indent == 2) { sub(/:$/, "", line); name = unquote(line) }
		else if (line ~ /^displayName: /) shown[name] = setting(line)
		else fail("unknown property setting " line)
	} else if (indent == 2 && line ~ /^- type: /) {
		close_groups(views, -1)
		view_type[++views] = setting(line)
		if (view_type[views] == "kanban") view_type[views] = "board"
		if (view_type[views] !~ /^(table|list|cards|gallery|board)$/) fail("unknown view " line)
		section = ""
	} else if (indent == 4 && line !~ /^- /) {
		close_groups(views, -1)
		section = line
		sub(/:.*/, "", section)
		if (section == "name") view_name[views] = setting(line)
		else if (section == "limit") limit[views] = setting(line) + 0
		else if (section == "filters" && setting(line) != "") add_filter(views, 4, setting(line))
		else if (section ~ /^(image|imageFit|imageAspectRatio|cardSize|markers|separator|indentProperties)$/ && view_type[views] != "table") option[views, section] = setting(line)
		else if (section == "boardProperty") option[views, "group"] = setting(line)
		else if (section ~ /^group(By|Order)$/ && view_type[views] != "board") fail("only boards can group")
		else if (section == "groupOrder") option[views, "groups"] = 0
		else if (section !~ /^(filters|order|sort|groupBy|columnSize|rowHeight)$/) fail("unknown view setting " line)
	} else if (section == "filters") add_filter(views, indent, line)
	else if (section == "order" && line ~ /^- /) columns[views, ++ncolumns[views]] = unquote(substr(line, 3))
	else if (section == "sort" && line ~ /^- property: /) {
		if (sort_by[views] != "") fail("only one sort property")
		sort_by[views] = setting(line)
	} else if (section == "sort" && line ~ /^direction: /) descending[views] = (line == "direction: DESC")
	else if (section == "groupOrder" && line ~ /^- /) {
		sub(/^- +/, "", line)
		# null = notes w/o the property
		group_order[views, ++option[views, "groups"]] = line == "null" ? "" : unquote(line)
	} else if (section == "groupBy" && line ~ /^property: /) option[views, "group"] = setting(line)
	else if (section == "groupBy" && line ~ /^direction: /) option[views, "group_down"] = (line == "direction: DESC")
	else if (section != "columnSize") fail("unknown line " line)
	next
}
FILENAME == ARGV[2] {
	split($0, part, "\t")
	page = part[page_column["page"]]
	pages[++rows] = page
	for (name in page_column) field[page, name] = part[page_column[name]]
	name = tolower(field[page, "path"])
	page_named[name] = page
	if (!(last_part(name) in page_named)) page_named[last_part(name)] = page
	next
}
FILENAME == ARGV[4] {
	split($0, part, "\t")
	known[part[2]] = 1
	other[part[1], part[2]] = part[3]
	is_list[part[1], part[2]] = part[4]
	next
}
{
	split($0, part, "\t")
	linked[part[1], part[2]] = 1
}
END {
	if (failed) exit 1
	close_groups(top == "filters" ? 0 : views, -1)
	if (!views) fail("no views")
	for (v = 1; v <= views; v++) {
		if (!ncolumns[v]) columns[v, ++ncolumns[v]] = "file.name"
		by = sort_by[v] == "" ? "file.name" : sort_by[v]
		found = 0
		for (row = 1; row <= rows; row++) {
			page = pages[row]
			if (filter[0] != "" && !truthy(evaluate(filter[0], page))) continue
			if (filter[v] != "" && !truthy(evaluate(filter[v], page))) continue
			key = typed(text(cell(page, by)))
			for (j = ++found; j > 1; j--) {
				if (!(descending[v] ? less(keys[j - 1], key) : less(key, keys[j - 1]))) break
				keys[j] = keys[j - 1]
				order[j] = order[j - 1]
			}
			keys[j] = key
			order[j] = page
		}
		if (limit[v] && found > limit[v]) found = limit[v]
		if (ext == "gmi") {
			print "## " view_name[v]
			print ""
			for (i = 1; i <= found; i++) print "=> /" order[i] ".gmi " name_of(order[i])
			print ""
			continue
		}
		if (view_type[v] != "table") {
			print "<div class=\"view\">"
			print "<p class=\"view-name\">" esc(view_name[v]) "</p>"
			if (view_type[v] == "list") show_list(v, found)
			else if (view_type[v] == "board") show_board(v, found)
			else show_cards(v, found)
			print "</div>"
			continue
		}
		print "<div class=\"scroll\"><table>"
		print "<caption>" esc(view_name[v]) "</caption>"
		printf "<thead><tr>"
		for (c = 1; c <= ncolumns[v]; c++) {
			printf "<th scope=\"col\">%s</th>", esc(heading_of(columns[v, c]))
		}
		print "</tr></thead>"
		print "<tbody>"
		for (i = 1; i <= found; i++) {
			printf "<tr>"
			for (c = 1; c <= ncolumns[v]; c++) printf "<td>%s</td>", html(cell(order[i], columns[v, c]))
			print "</tr>"
		}
		print "</tbody>"
		print "</table></div>"
	}
}
