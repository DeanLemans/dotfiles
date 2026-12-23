# callout marks of prepare.awk (zzfold<open|shut|none>zz<type>zz<title>) > <aside>/<details>
# <!-- --> = prepare.awk keeps quotes apart w/ it
$0 == "<!-- -->" { next }
# raw html quote on 1 line ≠ ours
/<blockquote>.*<\/blockquote>/ { print held $0; held = ""; next }
held != "" && /^<p>zzfold(open|shut|none)zz[a-z]+zz.*<\/p>$/ {
	fold = substr($0, 10, 4)
	title = substr($0, 16, length($0) - 19)
	type = substr(title, 1, index(title, "zz") - 1)
	title = substr(title, length(type) + 3)
	tag[depth] = (fold == "none") ? "aside" : "details"
	sub(/<blockquote>\n$/, "<" tag[depth] " class=\"callout " type "\"" (fold == "open" ? " open" : "") ">", held)
	print held (fold == "none" ? "\n<p class=\"callout-title\">" title "</p>" : "<summary>" title "</summary>")
	held = ""
	next
}
{ printf "%s", held; held = "" }
/<blockquote>$/ {
	tag[++depth] = ""
	held = $0 "\n"
	next
}
depth && /<\/blockquote>/ {
	if (tag[depth] != "") sub(/<\/blockquote>/, "</" tag[depth] ">")
	depth--
}
{ print }
END { printf "%s", held }
