# colors in code blocks: comments, strings, numbers + keywords. languages not in BEGIN stay plain
function language(names, comment, quotes, words,    name, word, n, i, j, w) {
	n = split(names, name, " ")
	w = split(words, word, " ")
	for (i = 1; i <= n; i++) {
		comment_of[name[i]] = comment
		quotes_of[name[i]] = quotes
		for (j = 1; j <= w; j++) keyword[name[i], word[j]] = 1
	}
}
BEGIN {
	language("sh bash fish", "#", "\"'", "if then else elif fi for in while until do done case esac function return exit export local set unset shift trap read eval exec source end begin and or not switch")
	language("js javascript", "//", "\"'`", "const let var function return if else for of in while do switch case break continue new delete typeof class extends this null undefined true false async await import export from default try catch finally throw")
	language("python py gdscript", "#", "\"'", "def func class class_name extends return if elif else for in while match pass break continue import from as with try except finally raise lambda and or not is None null True False true false var const signal enum static await self yield")
	# ' is no string there
	language("clojure scheme lisp", ";", "\"", "def defn defmacro define define-public define-module use-modules lambda fn let let* letrec loop recur if cond when unless case do begin set! quote ns require nil true false")
}

function paint(kind, text) { return "<span class=\"" kind "\">" esc(text) "</span>" }
# length of string that text is still in, closes `quote` at its end
function string_length(text, from,    i, c) {
	for (i = from; i <= length(text); i++) {
		c = substr(text, i, 1)
		# sh has no \ inside of ''
		if (c == "\\" && !(quote == "'" && comment_of[lang] == "#")) i++
		else if (c == quote) { quote = ""; return i }
	}
	return length(text)
}
# quote stays open over lines
function colored(line,    out, size, first, before) {
	out = before = ""
	while (line != "") {
		first = substr(line, 1, 1)
		if (quote != "") {
			size = string_length(line, 1)
			out = out paint("string", substr(line, 1, size))
		} else if (index(line, comment_of[lang]) == 1 && (first != "#" || before ~ /^[ \t]?$/)) {
			return out paint("comment", line)
		} else if (index(quotes_of[lang], first)) {
			quote = first
			size = string_length(line, 2)
			out = out paint("string", substr(line, 1, size))
		} else if (match(line, /^[A-Za-z_][A-Za-z0-9_*!-]*/)) {
			size = RLENGTH
			first = substr(line, 1, size)
			out = out ((lang, first) in keyword ? paint("keyword", first) : esc(first))
		} else if (match(line, /^[0-9][0-9.]*/)) {
			size = RLENGTH
			out = out paint("number", substr(line, 1, size))
		} else {
			# $in is no keyword, \" no string
			size = match(line, /^\$[A-Za-z0-9_]+/) ? RLENGTH : first == "\\" ? 2 : 1
			out = out esc(substr(line, 1, size))
		}
		before = substr(line, size, 1)
		line = substr(line, size + 1)
	}
	return out
}

match($0, /<pre><code class="language-[a-z]+">/) {
	start = RSTART + RLENGTH
	lang = substr($0, RSTART + 27, RLENGTH - 29)
	if (lang in comment_of) {
		inside = 1
		quote = ""
		printf "%s", substr($0, 1, start - 1)
		$0 = substr($0, start)
	}
}
inside && /^<\/code><\/pre>/ { inside = 0 }
inside { $0 = colored(unescape($0)) }
{ print }
