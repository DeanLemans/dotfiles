# footnote numbers > buttons w/ popup (site.css). list at end stays for paper + link back
/<div class="footnotes"/ { inside = 1; depth = 0 }
!inside {
	line = $0
	out = ""
	while (match(line, /<a href="#fn[0-9]+" role="doc-noteref">[^<]*<\/a>/)) {
		number = substr(line, RSTART + 12, RLENGTH)
		sub(/".*/, "", number)
		out = out substr(line, 1, RSTART - 1) "<button type=\"button\" class=\"noteref\" popovertarget=\"popup" number \
			"\" style=\"anchor-name:--note" number "\" aria-label=\"Footnote " number "\">" number "</button>"
		line = substr(line, RSTART + RLENGTH)
	}
	print out line
	next
}
{
	print
	if (match($0, /^<li id="fn[0-9]+">/)) {
		number = substr($0, 11, RLENGTH - 12)
		popups = popups "<div popover class=\"popup\" id=\"popup" number "\" style=\"position-anchor:--note" number "\">\n"
		items = 1
		copy = substr($0, RLENGTH + 1)
	} else copy = $0
	line = copy
	if (items) {
		items += gsub(/<li[ >]/, "", line) - gsub(/<\/li>/, "", line)
		if (!items) sub(/<\/li>$/, "", copy)
		sub(/(&#160;)?<a href="#fnref[0-9]+"[^>]*>[^<]*<\/a>/, "", copy)
		# same id twice is not allowed
		gsub(/ id="[^"]*"/, "", copy)
		popups = popups copy "\n" (items ? "" : "</div>\n")
	}
	line = $0
	depth += gsub(/<div/, "", line) - gsub(/<\/div>/, "", line)
	if (depth <= 0) {
		printf "%s", popups
		popups = ""
		inside = 0
	}
}
