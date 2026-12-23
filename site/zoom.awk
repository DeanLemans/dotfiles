# images > button w/ <dialog> of same image. dialogs go at end ∵ not allowed inside <p>
# popover on it = for browsers w/o commandfor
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
			target = " commandfor=\"zoom" count "\" popovertarget=\"zoom" count "\""
			tag = "<button type=\"button\" class=\"zoom\"" target " command=\"show-modal\"" name ">" tag "</button>"
			# lazy: loads on open
			dialogs = dialogs "<dialog popover class=\"lightbox\" id=\"zoom" count "\" aria-label=\"Enlarged image\"><button type=\"button\"" target \
				" command=\"close\" popovertargetaction=\"hide\" aria-label=\"Close\"><img loading=\"lazy\" decoding=\"async\" " source " alt=\"\"></button></dialog>\n"
		}
		out = out tag
	}
	print out line
}
END { printf "%s", dialogs }
