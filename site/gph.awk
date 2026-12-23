# gemtext > geomyidae menu (.gph)
function print_text(text) {
	gsub(/\|/, "/", text)
	print "[i|" text "|Err|server|port]"
}
/^```/ { pre = !pre; next }
pre { print_text($0); next }
/^=> / {
	url = $2
	text = substr($0, index($0, $2) + length($2) + 1)
	if (text == "") text = url
	gsub(/\|/, "/", text)
	if (is_url(url)) {
		print "[h|" text "|URL:" url "|server|port]"
	} else {
		if (is_image(url)) {
			print "[I|" text "|" url "|server|port]"
			next
		}
		if (is_media(url)) {
			print "[" (url ~ /\.(mp3|ogg|flac)$/ ? "s" : "9") "|" text "|" url "|server|port]"
			next
		}
		sub(/\.gmi$/, ".gph", url)
		print "[1|" text "|" url "|server|port]"
	}
	next
}
{ print_text($0) }
