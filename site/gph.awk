# gemtext (stdin) -> geomyidae menu (.gph). links to other pages are absolute site paths
# usage: awk -f gph.awk page.gmi > page.gph
function info(text) {
	gsub(/\|/, "/", text)
	print "[i|" text "|Err|server|port]"
}
/^```/ { pre = !pre; next }
pre { info($0); next }
/^=> / {
	url = $2
	text = substr($0, index($0, $2) + length($2) + 1)
	if (text == "") text = url
	gsub(/\|/, "/", text)
	if (url ~ /^[a-z][a-z0-9+.-]*:/) {
		print "[h|" text "|URL:" url "|server|port]"
	} else {
		if (url ~ /\.(png|jpe?g|webp|gif|svg|avif)$/) {
			print "[I|" text "|" url "|server|port]"
			next
		}
		sub(/\.gmi$/, ".gph", url)
		print "[1|" text "|" url "|server|port]"
	}
	next
}
{ info($0) }
