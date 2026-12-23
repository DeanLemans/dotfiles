# images > button w/ popover of same image
# not in links + summaries (button inside is invalid), not in canvases
{
	line = $0
	if (!canvas && line ~ /<div class="canvas"/) canvas = 1
	if (canvas) {
		print
		depth += gsub(/<div/, "", line) - gsub(/<\/div>/, "", line)
		if (depth <= 0) canvas = depth = 0
		next
	}
	out = ""
	while (match(line, /<a [^>]*>|<\/a>|<summary>|<\/summary>|<img [^>]*>/)) {
		tag = substr(line, RSTART, RLENGTH)
		out = out substr(line, 1, RSTART - 1)
		line = substr(line, RSTART + RLENGTH)
		if (tag ~ /^<(a |summary)/) busy = 1
		else if (tag ~ /^<\//) busy = 0
		else if (!busy && match(tag, /src="[^"]*"/)) {
			source = substr(tag, RSTART, RLENGTH)
			name = (tag ~ / alt="[^"]+"/) ? "" : " aria-label=\"Enlarge image\""
			count++
			# span ∵ no div inside <p>. lazy: loads on open
			tag = "<button type=\"button\" class=\"zoom\" popovertarget=\"zoom" count "\"" name ">" tag "</button>" \
				"<span popover class=\"lightbox\" id=\"zoom" count "\"><button type=\"button\" popovertarget=\"zoom" count \
				"\" popovertargetaction=\"hide\" aria-label=\"Close\"><img loading=\"lazy\" decoding=\"async\" " source " alt=\"\"></button></span>"
		}
		out = out tag
	}
	print out line
}
