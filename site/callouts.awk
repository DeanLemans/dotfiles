# callout marks of prepare.awk > <aside>/<details>
# <!-- --> = prepare.awk keeps quotes apart w/ it
$0 == "<!-- -->" { next }
# raw html quote on 1 line ≠ ours
/<blockquote>.*<\/blockquote>/ { print held $0; held = ""; next }
held != "" && read_callout_mark($0, mark) {
	tag[depth] = (mark["fold"] == "none") ? "aside" : "details"
	sub(/<blockquote>\n$/, "<" tag[depth] " class=\"callout " mark["type"] "\"" (mark["fold"] == "open" ? " open" : "") ">", held)
	print held (mark["fold"] == "none" ? "\n<p class=\"callout-title\">" mark["title"] "</p>" : "<summary>" mark["title"] "</summary>")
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
