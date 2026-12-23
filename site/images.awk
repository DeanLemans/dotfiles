# own images in finished pages > their webp + its size ∴ text doesnt jump while they load: -v root=<dir> <vipsheader output> pages...
# --ratio: site.css needs it for images higher than screen
# first image loads at once ∵ its probably on screen, rest stay lazy
function add_size(tag,    name, small, width, shown) {
	if (!match(tag, / src="[^"]*"/)) return tag
	name = substr(tag, RSTART + 6, RLENGTH - 7)
	small = name (name ~ /\.webp$/ ? "" : ".webp")
	if (!(small in widths)) return tag
	tag = substr(tag, 1, RSTART + 5) small substr(tag, RSTART + RLENGTH - 1)
	width = widths[small]
	if (!match(tag, / width="[^"]*"/)) sub(/>$/, " width=\"" width "\" height=\"" heights[small] "\">", tag)
	else if (tag !~ / height="/) {
		shown = substr(tag, RSTART + 8, RLENGTH - 9)
		# 50% has no height
		if (shown ~ /^[0-9]+$/) sub(/>$/, sprintf(" height=\"%d\">", shown * heights[small] / width + 0.5), tag)
	}
	if (!sub(/ style="/, "&--ratio:" ratios[small] ";", tag)) sub(/>$/, " style=\"--ratio:" ratios[small] "\">", tag)
	return tag
}
function write_page(    i) {
	if (page == "") return
	for (i = 1; i <= count; i++) print lines[i] > page
	close(page)
}
FILENAME == ARGV[1] {
	# /root/dir/a.png.webp: 1600x1200 uchar, 3 bands, srgb, webpload
	if (!match($0, /: [0-9]+x[0-9]+ /)) stop_build("cant read image size: " $0)
	small = substr($0, length(root) + 1, RSTART - length(root) - 1)
	split(substr($0, RSTART + 2, RLENGTH - 3), size, "x")
	widths[small] = size[1]
	heights[small] = size[2]
	ratios[small] = sprintf("%.3f", size[1] / size[2])
	next
}
FNR == 1 {
	write_page()
	page = FILENAME
	count = 0
	first = 1
}
{
	line = $0
	out = ""
	while (match(line, /<img [^>]*>/)) {
		tag = substr(line, RSTART, RLENGTH)
		out = out substr(line, 1, RSTART - 1)
		line = substr(line, RSTART + RLENGTH)
		if (first) sub(/ loading="lazy"/, "", tag)
		first = 0
		out = out add_size(tag)
	}
	lines[++count] = out line
}
END { if (!failed) write_page() }
