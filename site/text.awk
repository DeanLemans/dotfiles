# html of note > `/page.html TAB its text`, entities stay: -v page=<page>
/<svg/, /<\/svg>/ { next }
{
	# inside a word
	gsub(/<\/?(a|b|i|em|strong|code|span|mark|del|s)( [^>]*)?>/, "")
	gsub(/<[^>]*>/, " ")
	text = text " " $0
}
END {
	gsub(/[ \t]+/, " ", text)
	print "/" page ".html\t" substr(text, 2)
}
