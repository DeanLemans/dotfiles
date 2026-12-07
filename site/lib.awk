# shared by the awk scripts of the build: awk -f lib.awk -f <script>.awk

# file or heading name > address: lowercase a-z 0-9 . _ - /, spaces become - (canvas.jq has the same)
function slug(s) {
	s = tolower(s)
	gsub(/ /, "-", s)
	gsub(/[^a-z0-9._\/-]/, "", s)
	return s
}

function esc(s) {
	gsub(/&/, "\\&amp;", s)
	gsub(/</, "\\&lt;", s)
	gsub(/>/, "\\&gt;", s)
	gsub(/"/, "\\&quot;", s)
	return s
}
